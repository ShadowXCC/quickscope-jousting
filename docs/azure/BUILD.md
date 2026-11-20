# Quickscope Jousting on Azure: the build

From an empty subscription to a live service, step by step. Each step says **what it does, what to
expect, and how to check it**, and each Azure idea is explained where it first comes up. Written at
M25 (v0.25.0), as it was first done on 2026-11-19. The measurements in it are from that run.

Why it is built this way: [ARCHITECTURE.md](ARCHITECTURE.md). Running it day to day:
[OPERATIONS.md](OPERATIONS.md) (M26).

> **Why boxes** like this one link back to the decision in
> [DESIGN.md, "Online play"](../DESIGN.md#online-play-m23-m28).

**The order, in short:**

| # | Step | Who | How long |
|---|---|---|---|
| 0 | Run it all on this machine first (Compose) | anyone | 2 min |
| 1 | An Azure account | you, in a browser | once |
| 2 | The tools, pinned in `.tools/` | `tools/setup_cloud.sh` | 1 min |
| 3 | Sign in, and bootstrap the Terraform state | `tools/az.sh login`, `tools/azure_bootstrap.sh` | ~15 min the first time |
| 4 | The shared root | `tools/azure_deploy.sh shared` | ~3 min |
| 5 | An environment | `tools/azure_deploy.sh prod` | ~10 min |
| 6 | Its secrets | `tools/azure_secrets.sh prod` | seconds |
| 7 | The shared root again (the admin page's sign-in) | `tools/azure_deploy.sh shared` | 1 min |
| 8 | Prove it works | `tools/azure_check.sh prod` | ~5 min |
| 9 | GitHub: the repo, CI, OIDC, Deploy | `tools/gh.sh`, `tools/azure_github.sh` | 10 min |
| 10 | dev: stand up, test, tear down | `tools/azure_deploy.sh dev`, `tools/azure_destroy.sh dev` | 15 min |
| 11 | Open the queues (M26) | `tools/qsj_admin.sh --env prod queue ...` | seconds |

---

## 0. First, on this machine

Everything Azure runs also runs here on **Docker Compose**: SQL Server in a container, the
migration, the service, and game servers started through the Docker socket in place of Container
Instances. Steam and Entra are stood in for. Nothing leaves the machine.

```bash
tools/compose.sh up          # builds the two images if missing, starts, waits until healthy
tools/compose_check.sh       # rides a real match through it: sign-in, admin, a server, a result
tools/qsj_admin.sh servers   # the admin CLI against Compose
```

- **What to expect:** `COMPOSE CHECK PASS` and 31 `ok` lines in under 30 s. The admin page is at
  <http://127.0.0.1:48080/admin/>, and the dev admin key is `QSJ_ADMIN_DEV_KEY` in
  `deploy/compose/.env`.
- **Check:** `docker ps` shows `qsj-service-1` and `qsj-sql-1` healthy.
- **Tests:** `cd service && ../tools/dotnet.sh test` runs 45 unit tests and 10 integration tests. The
  integration tests start their own SQL Server with **Testcontainers** (a library that starts a
  throwaway container per test run).
- `tools/compose.sh down` removes it all, the database included.

---

## 1. The Azure account

**Concept: tenant and subscription.** Signing up makes two things.
- A **tenant**: your Microsoft Entra ID directory (users, groups, app registrations), here
  "Default Directory", `<you>gmail.onmicrosoft.com`.
- A **subscription**: the billing container that resources live in, here "Azure subscription 1".

Every Azure resource sits in a **resource group** inside the subscription, and every action is
checked against **role assignments** (RBAC: who, which role, on what scope).

**The free account:** $200 of credit for **30 days**, plus monthly free grants that last longer
(ARCHITECTURE.md §3). After 30 days, keeping the free grants means upgrading to pay-as-you-go. The
budget (step 4) watches for that day.

This account was opened on **2026-11-18**, so the credit runs to about **2026-12-18**.

---

## 2. The tools

```bash
tools/setup_cloud.sh
```

It fetches each tool pinned and checks it against its publisher's checksum, into `.tools/`
(gitignored):

| Tool | Version | Why |
|---|---|---|
| .NET SDK | 10.0.404 (runtime 10.0.15, LTS to 2028-11-14) | the service |
| Terraform | 1.17.2 | the infrastructure |
| Azure CLI | 2.93.0 (from PyPI, its own venv) | sign-in, the bootstrap, the checks |
| GitHub CLI | 2.105.0 | the repository, Actions, Releases |

Nothing is installed system-wide, and the wrappers `tools/dotnet.sh`, `tools/tf.sh`, `tools/az.sh`
and `tools/gh.sh` keep each tool's sign-in and caches in `.tools/` too (`tools/cloud_env.sh`).
`rm -rf .tools` removes the lot, sign-ins included.

---

## 3. Sign in, and bootstrap

```bash
tools/az.sh login
tools/azure_bootstrap.sh
```

**Sign-in** opens a Microsoft page in your browser, which returns to a local port when you finish.
The token is cached in `.tools/azure-config/`. **Check:** `tools/az.sh account show -o table` names
the subscription.

> **Found at M25: prefer the browser sign-in.** The tenant's *security defaults* (Entra's free
> baseline: MFA for everyone, legacy sign-ins blocked) cut off the CLI's session after a few hours
> with `AADSTS530035`. A fresh `--use-device-code` sign-in then claimed success and saved nothing,
> and the browser sign-in worked. Device codes are a phishing favourite, which is why security
> defaults treat them warily. Use `--use-device-code` only on a machine with no browser.

**The bootstrap** makes what Terraform needs before it can run, since Terraform cannot create the
storage its own state lives in:

1. **Registers resource providers.** Each Azure service is a *resource provider*
   (`Microsoft.App`, `Microsoft.Sql`, ...), and a new subscription must opt in to each before using
   it. This is the slow part: eleven took **14 minutes** on 2026-11-19.
   It also asks SQL which regions it may use, before any server is tried (next box).
2. **Makes `rg-qsj-shared`** in East US 2.
3. **Makes the state storage account** `stqsjtf<random>` with **account keys turned off**, so only
   Entra sign-in works and nobody can use a leaked key. It has blob **versioning** (every state
   write is kept, so a bad apply can be rolled back) and 14-day **soft delete**.
4. **Gives you Storage Blob Data Contributor** on it. With keys off, being Owner isn't enough to
   read blobs: data access is its own role.
5. **Writes three local files:**
   - `deploy/terraform/backend.hcl`: the account's name (committed: just a name).
   - `deploy/terraform/azure.env`: your subscription and tenant (gitignored).
   - `deploy/terraform/shared/budget.auto.tfvars`: your sign-in address for budget alerts (gitignored).

> **Found at M25: SQL may be closed in a region for your subscription.** Free and trial
> subscriptions are kept out of busy regions. Here SQL refused East US 2, East US, West US, West US 2,
> and North and South Central US, and said so only when the server was being made. SQL's
> *capabilities* API answers first:
> ```bash
> tools/az.sh rest --method get --query reason -o tsv --url \
>   "https://management.azure.com/subscriptions/$ARM_SUBSCRIPTION_ID/providers/Microsoft.Sql/locations/eastus2/capabilities?api-version=2023-08-01"
> ```
> Empty means open. This build's database is in **Central US**; everything else stays in East US 2
> (decided during the build: DESIGN.md "Settled at Start M25"). A support request ("Service and
> subscription limits") can open a region.

**Concept: Terraform state.** Terraform records what it made in a **state file**, so the next run
knows what exists. Kept in Azure Storage it survives this machine, can be **locked** (a blob lease)
so two runs never write at once, and is readable by CI. It holds every attribute of every resource,
which is why no secret is ever given to Terraform (step 6).

**Check:** `tools/az.sh storage blob list --account-name <account> -c tfstate --auth-mode login`
answers (empty) without a key.

---

## 4. The shared root

```bash
tools/azure_deploy.sh shared
```

This shows `terraform plan` (what would change) and applies it when you say `y`. It makes, once for
the subscription:

- **The container registry** `acrqsj<random>`, Basic. **Check:** `tools/az.sh acr list -o table`.
- **The resource groups** `rg-qsj-{dev,prod}` and `rg-qsj-{dev,prod}-servers`.
- **Nine managed identities and their role assignments.** **Concept: managed identity** — an Entra
  identity that Azure hands tokens to inside a resource it is attached to, so code signs in with no
  secret. *User-assigned* ones exist on their own and can be granted rights before what uses them
  exists. Which can do what: ARCHITECTURE.md §4.
- **Federated credentials** for GitHub Actions, so `ci.yml` and `deploy.yml` sign in with OIDC (step 9).
- **Entra apps** `qsj-{dev,prod}-admin`: the admin API's audience and the admin page's sign-in, with
  an **Admin app role** assigned to you. **Concept: app registration** — how Entra knows an
  application: its id, what it exposes (a scope, `admin.api`), what roles it defines, where sign-ins may
  return to.
- **SQL admin groups** `qsj-{dev,prod}-sql-admins`: you and the migrate identity.
- **The budget**: $10 a month, emails at 50%, 80%, 100% and on forecast. **Check:** Portal → Cost
  Management → Budgets.
- **The policy**: one *initiative* (a set of policies) assigned to the subscription. **Concept: Azure
  Policy** — rules ARM checks on every create and update; a *deny* refuses the request before
  anything exists or bills. **Check:** step 8 tries three forbidden things.
- **The cost workbook**: Portal → Monitor → Workbooks → *QSJ costs*.

> **Why** a shared root apart from the environments: it holds everything that needs Entra or the
> right to grant roles. Only a person applies it, so no automation can raise its own rights.
> (Decided at Start M25: shared + two groups per environment.)

---

## 5. An environment

```bash
tools/azure_deploy.sh prod          # the version is project.godot's; or name one
```

1. **Images.** Builds `qsj-service:<v>` and `qsj-server:<v>` if they aren't here, signs Docker in to
   the registry (`az acr login`, credentials kept in `.tools/docker-config`) and pushes both.
2. **Terraform** for the environment (`deploy/terraform/env`, state `env-prod.tfstate`): Log
   Analytics and Application Insights, Key Vault, the SQL server and its free database, the Container
   Apps environment, the service, and the migrate and janitor jobs.
3. **The migration**: starts the migrate job and waits for it. It applies EF Core's migrations and
   makes the service's identity a database user that can read and write rows.
4. **A smoke test**: `/healthz`, then `/v1/status`, which reads the database.

**What to expect:** about ten minutes the first time, most of it the SQL server and the Container
Apps environment. The last line names the URL.

**Check:**
```bash
curl https://ca-qsj-prod-eus2.<...>.azurecontainerapps.io/healthz        # ok
tools/az.sh containerapp show -n ca-qsj-prod-eus2 -g rg-qsj-prod --query properties.runningStatus
tools/az.sh sql db show -g rg-qsj-prod -s <server> -n qsj --query "{status:status, free:useFreeLimit}"
```

> **Why** azapi for the database: azurerm 5.14 has no argument for the free offer's
> `useFreeLimit`. `azapi` writes the ARM resource as ARM defines it, and Terraform still tracks it.

---

## 6. Secrets

```bash
tools/azure_secrets.sh prod
```

It puts the **Steam Web API key** (from `.secrets/steam_web_api_key`) and a fresh **token-signing
key** into the environment's Key Vault, then restarts the service if it is running. The values go
to `az` as files, never on a command line, where `ps` would show them.

**Check:** `tools/az.sh keyvault secret list --vault-name <vault> -o table` lists the two names.

> **Why** not Terraform: everything Terraform sets is written in plain text into its state.

`tools/azure_deploy.sh` runs this itself after applying, so a first deploy needs no extra step.
Without its keys the service refuses to start and says so in its log, which is intended. M25's first
deploy predated that, and its smoke test waited on a service that could not start until the secrets
went in by hand.

---

## 7. The shared root again

```bash
tools/azure_deploy.sh shared
```

The admin page signs in with Entra, which returns only to addresses the app lists. The service's URL
exists only once the environment does (Container Apps picks part of it), so the shared root reads it
from the environment's state and adds `<url>/admin/`. `tools/azure_deploy.sh prod` says when this is
needed.

---

## 8. Prove it works

```bash
tools/azure_check.sh prod                 # policy, the service, admin, a server on ACI, the janitor, SQL
STEAM=1 tools/azure_check.sh prod          # and a real Steam login (you show as "playing Spacewar")
```

It runs the done-when of M25 against the live environment. **Prod, 2026-11-19, all 18 passed:**

| # | What | Result |
|---|---|---|
| 1 | Policy | A Standard registry, a resource group in West US 2 and a Premium storage account: each refused with `RequestDisallowedByPolicy`, before anything existed |
| 2 | The service | `/healthz` answers; `/v1/status` reads SQL (Central US) from the service (East US 2) in 0.4 s while the database is online |
| 3 | Admin | An Entra token for `qsj-prod-admin` carries the Admin role and is believed; no token, the dev admin key and a stand-in Steam ticket are all refused |
| 4 | **A real Steam login** | A Web API ticket from the Steam client on this machine, made for the identity `qsj`, verified by the live service against Steam: the right SteamID and a name, read back from Azure SQL |
| 5 | **A game server on ACI** | Started by the service, said it was ready (signed), and two headless clients here reached its public UDP port and rode a match to the end on the service's tickets. The result landed in Azure SQL with the clients' digest. **Request to ready: 44 s** |
| 6 | The janitor | The server quit after its match; the janitor job removed its container group |
| 7 | The database | On the free offer, `AutoPause` when spent, pausing after 60 minutes |

Two first-run timings: the very first request to the service took **22.5 s** (a replica starting from
zero), and the ready note met `503 no address yet` twice before ACI reported the group's IP. That is
the case its retries exist for.

**By hand, the admin page:** open `<service url>/admin/` and choose *Sign in with Microsoft*. The
first time, Entra asks you to consent to the `admin.api` scope.

**Rolling the same version again** (as M25 did for a CSS fix): push the image under its tag, then
`tools/az.sh containerapp update -n ca-qsj-prod-eus2 -g rg-qsj-prod --image <registry>/qsj-service:<v>
--revision-suffix <new>`. The same image name alone makes no new revision, so nothing would pull.
Better is a new version.

---

## 9. GitHub

```bash
tools/gh.sh auth login --hostname github.com --git-protocol https --web --scopes repo,workflow
tools/gh.sh repo create ShadowXCC/quickscope-jousting --private
git remote add origin https://github.com/ShadowXCC/quickscope-jousting.git
git config --local credential.https://github.com.helper ""
git config --local --add credential.https://github.com.helper "!'$PWD/tools/gh.sh' auth git-credential"
tools/azure_github.sh
tools/azure_deploy.sh shared        # only if azure_github.sh printed a new sub_claim_prefix (below)
git push -u origin main
```

- **Sign-in** is a device code again (<https://github.com/login/device>). `gh` keeps the token in
  the desktop keyring when there is one (SYSTEM_CHANGES.md).
- **The credential helper is repo-local**: git asks `tools/gh.sh` for the token when pushing to
  github.com, and your global git config is untouched.
- **`tools/azure_github.sh`** does two things:
  1. It **customises the repository's OIDC subject** to carry the workflow file (ARCHITECTURE.md
     §4), so CI and Deploy, both on `main`, sign in to Azure as different identities.
  2. It sets five **repository variables**: tenant, subscription, the two identities' client ids,
     the state account. None is a secret: a client id opens nothing without a token GitHub signs.

> **Found at M25: immutable subjects.** GitHub gave this new repository *immutable subject
> claims*. Its OIDC subject names the owner and repository by numeric id too, so that a rename can
> never hand the Azure identity to a new repository of the old name:
> `repo:ShadowXCC@16102246/quickscope-jousting@1464640352:ref:refs/heads/main:job_workflow_ref:...`.
> `tools/azure_github.sh` prints it as `sub_claim_prefix`. The shared root's `github_subject_repo`
> must match it exactly, since a federated credential takes no wildcards.

**What runs where:**

| Workflow | When | Signs in to Azure as | Does |
|---|---|---|---|
| `ci.yml` | every push to `main`, every pull request | `id-qsj-gh-ci` (read only), on `main` only | the service's tests; both images; the gdUnit suite; `terraform fmt`, `validate`, and `plan` against dev |
| `deploy.yml` | run by hand: `tools/gh.sh workflow run deploy.yml -f env=prod -f version=v0.25.0` | `id-qsj-gh-deploy` | checks out the tag, builds and pushes both images, applies the environment, runs the migration, smoke-tests |

**Check:** `tools/gh.sh run list` shows CI, and `tools/gh.sh run view <id> --log-failed` explains a
failure. A failed Azure sign-in names the subject GitHub presented (`AADSTS700213` /
`AADSTS70021`), which is the thing to compare with the federated credential.

**M25's first Deploy** (prod, `v0.25.0`, 2026-11-19) took **4 minutes**. Its game server image, built
on the runner, rode a match on prod in `tools/azure_check.sh` straight after.

**A release** (decided at Start M25: built here, uploaded by script):

```bash
tools/release.sh            # exports Linux and Windows, zips them, writes the notes from Changes.md
tools/release.sh --publish  # tags vX.Y.Z, pushes the tag, creates the GitHub Release
tools/gh.sh workflow run deploy.yml -f env=prod -f version=vX.Y.Z   # the approval: deploys that tag
```

---

## 10. dev: stand up, test, tear down

```bash
tools/azure_deploy.sh dev && tools/azure_secrets.sh dev && tools/azure_deploy.sh shared
tools/azure_check.sh dev
YES=1 tools/azure_destroy.sh dev
```

dev is prod's shape with a server cap of 2, and one difference: **its app and jobs run inside prod's
Container Apps environment** (`host_environment` in `dev.tfvars`). This subscription may have only
one environment in all, a free-trial limit found at M25. The per-region usages API shows only the
per-region quota, so it said Central US was free when it was not:
```bash
tools/az.sh rest --method get -o table --query "value[].{name:name.value, used:currentValue, limit:limit}" \
  --url "https://management.azure.com/subscriptions/$ARM_SUBSCRIPTION_ID/providers/Microsoft.App/locations/eastus2/usages?api-version=2024-03-01"
```
It exists to try an infrastructure change before prod sees it, then goes.

**M25's cycle, 2026-11-19:**

| Step | Took |
|---|---|
| up | 3 min 8 s (finishing what an earlier attempt left) |
| down | 59 s |
| up again from nothing | 4 min 38 s |
| down, then up again | 4 min 18 s |
| `tools/azure_check.sh dev` | 1 min 47 s: all 17 checks, a 36 s cold start |
| down | 56 s; the group is left empty |

A standup is quick because it makes no environment. `tools/azure_destroy.sh` deletes its game servers, then everything Terraform made
for it (the vault is purged, so its name is free again). Its resource groups, identities and Entra
app stay, being the shared root's.

---

## 11. Open the queues (M26)

```bash
tools/qsj_admin.sh --env prod queue casual open
tools/qsj_admin.sh --env prod queue ranked open
tools/qsj_admin.sh --env prod queue grand open     # the Grand Tourney (M27)
tools/qsj_admin.sh --env prod queues            # all three open, no message
```

**2v2 (M28) has no switch of its own:** casual 2v2 opens and closes with casual, ranked 2v2 with
ranked, and a 2v2 Grand Tourney with the Grand Tourney's. Nothing new to deploy for it, and no migration.

A new database's queues are **closed**, reading "Not open yet." to anyone who opens CASUAL or RANKED:
the switches live in the database's Settings table, and a queue nobody has opened is closed. Opening
them is an admin's act, recorded in the audit, and the same switch closes one later with a line players
read (OPERATIONS.md §3).

**What to expect:** the game's queue page lights FIND A JOUST within its 30 s settings cache.

**Check:** `curl -s <service url>/v1/status` lists both as open. Then by hand, PC against the Deck on a
second Steam account (the one test only people can run): both queue casual, accept, ride, and press
REMATCH; then ranked, and each Reckoning shows "Placement 1/5".

> **Why** the migration (`Ranked`, M26) needs no step of its own: Deploy runs the migrate job before
> the new service takes traffic, and it only adds a table and nullable columns, so the M25 service
> would run on it unchanged if a rollback were needed.

---

## Tearing it all down

```bash
YES=1 tools/azure_destroy.sh dev
CONFIRM=prod tools/azure_destroy.sh prod
tools/tf.sh -chdir=deploy/terraform/shared destroy      # registry, identities, Entra, policy, budget
tools/az.sh group delete -n rg-qsj-shared --yes          # the state storage, last
```

Then nothing is left that bills. The Entra tenant itself stays, and costs nothing.
