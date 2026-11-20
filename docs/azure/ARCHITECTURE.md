# Quickscope Jousting on Azure: the architecture

What runs where, why each piece was chosen over the alternatives, what it costs, and how it is
secured. Written at M25 (v0.25.0). [BUILD.md](BUILD.md) is the step-by-step that stands it up;
[STUDY_GUIDE.md](STUDY_GUIDE.md) (M27) condenses all four documents into the concepts, mapped to the
exams.

The decisions behind this are recorded in [DESIGN.md, "Online play"](../DESIGN.md#online-play-m23-m28).
Where this document says *decided*, the decision was the user's, asked at planning (v0.22.2) or at
Start M25. Everything else is a default and is marked as one.

---

## 1. The picture

```
 Player (Godot client, PC/Deck)                       Azure · East US 2 (SQL: Central US)
 ┌──────────────────────────┐   HTTPS (REST)          ┌────────────────────────────────────────┐
 │ game                      │ ──────────────────────▶ │ Container Apps: ca-qsj-prod-eus2       │
 │  Steam ticket (GodotSteam)│ ◀── token, match ───── │  C# / ASP.NET Core, .NET 10            │
 └────────────┬─────────────┘                         │  0 to 1 replica · 0.25 vCPU · 0.5 GiB  │
              │ ENet over UDP 47910                    └──┬──────────┬──────────┬──────────┬────┘
              │ + join ticket                             │ ARM      │ Entra    │ Entra    │ Steam
              ▼                                           ▼          ▼          ▼          ▼ Web API
 ┌──────────────────────────┐   POST ready/result   ┌─────────┐ ┌─────────┐ ┌─────────┐ api.steam-
 │ Container Instances        │ ───────────────────▶ │ create/ │ │Azure SQL│ │Key Vault│ powered.com
 │ qsj-m-xxxxxxxxxx           │   (HMAC-signed)      │ delete  │ │free offer│ │2 secrets│
 │ headless Godot server      │                      └─────────┘ └─Central─┘ └─────────┘
 │                            │                                  US
 │ 1 vCPU · 1 GB · public IP  │
 └──────────────────────────┘
   one container group per match, in rg-qsj-prod-servers

 Also: ACR Basic (images) · Log Analytics + Application Insights · Container Apps Jobs (migrate,
 janitor) · a budget · Azure Policy · a cost workbook · managed identities · Terraform state in
 Azure Storage · GitHub Actions signing in with OpenID Connect
```

**The flow of one match** (M25 starts it from the admin page or CLI; M26's queue will do the same):

1. The service makes a **match** row in SQL with two random 32-byte keys: one signs join tickets,
   one checks what the server reports.
2. It asks **Azure Resource Manager** to create a **container group** in `rg-qsj-<env>-servers`. The
   orders go in as an ordinary environment variable and the keys as **secure** ones, which ARM
   never returns. It returns at once, since the group comes up in its own time.
3. ACI pulls `qsj-server:<build>` from the registry with the **pull identity**, gives the group a
   public IP, and starts the headless Godot server. Once listening on UDP 47910, the server
   **POSTs a ready note**, signed with the report key. Only then does the service record the
   address: a client dials for 10 s, so handing out an address early would waste its attempts.
4. Players get **join tickets** (JWTs, two minutes) and dial the IP directly over UDP. Azure only
   carries the packets.
5. The server POSTs the **result**, signed. The service records it and deletes the keys. The server
   lingers 30 s (a casual rematch will live there at M26), then quits.
6. The **janitor** job, every 15 minutes, deletes container groups that have finished or outlived
   their lifetime. It reads only their tags, never the database.

---

## 2. Each service, and why

### Azure Container Apps: the service

**What it is.** A managed platform for containers, built on Kubernetes, where you never see the
Kubernetes. You give it an image, CPU and memory, and scaling rules. It gives you HTTPS ingress
with a certificate, revisions, logs and scale to zero.

**Why here.**
- **Scale to zero.** With no requests, no replica runs and nothing is billed. The monthly free
  grant (180,000 vCPU-seconds, 360,000 GiB-seconds, 2 million requests) covers a hobby service
  many times over.
- **HTTPS and a URL for free**: `https://ca-qsj-prod-eus2.<random>.eastus2.azurecontainerapps.io`.
- **Managed identity** for pulling images and calling Azure: no passwords.

**Its limits, which shaped the design.**
- **One environment in the whole subscription** (found at M25: a free-trial limit). prod's is it, so
  **dev's app and jobs run inside prod's environment**, as separate apps. dev keeps its own database,
  vault and Application Insights; its console logs land in prod's workspace. An environment-level
  change can't be tried on dev first, which is the price. An upgrade to pay-as-you-go is the usual way
  out of trial limits.
- **HTTP and TCP only, never UDP.** The game's ENet traffic is UDP, so game servers cannot live
  here. That is why they are on Container Instances.
- **At most one replica** (decided). From M26 the queues live in memory, and two replicas would hold
  two queues. Scaling out later would mean moving queue state to a store (Redis, or SQL with row
  locks), which is the classic "how would you scale this" answer.
- **A cold start.** The first request after scale-to-zero waits for a replica to start. Measured at
  M25: 22.5 s the first time, and over 60 s after a long idle. With the database paused as well, the
  first call that reads it took about 2 min 13 s in all (73 s of it the database resuming). Awake,
  0.14 s. M26's queue allows for it: opening Multiplayer pings `/healthz` (a replica starts, the
  database stays paused), opening a queue page signs in (the database wakes), and the page reads
  "Waking the lists…" meanwhile.

**The queue, from M26.** Casual and Ranked Joust's matchmaker runs inside the service, ticking twice
a second over the players waiting, in memory. Each player holds a **WebSocket** to `/v1/queue` while a
queue page is open or a queue runs: the service pushes "found", "accepted", "ready" (with the
server's address and the player's own ticket) the moment they happen, and the client never polls.
Container Apps' ingress carries WebSockets on the same HTTPS endpoint, and an open connection counts
as a request in flight, so **a replica is never scaled away from under someone in a queue**, and costs
nothing when nobody is. A restart empties the queues; clients reconnect in 3 s and queue again.

**The Grand Tourney's lobbies, from M27.** Beside the queues, in the same memory and over the same
WebSocket: public lobbies filled first come first served, private ones by a code the service makes,
eight places, ready-up. When everyone in one is ready the service sends every client the draw's seed
(each client draws the same bracket from it and shows it while the server starts) and asks
Container Instances for **one server for the whole tourney**, with a 3-hour lifetime rather than a
joust's 90 minutes. The server rides the bracket one match at a time while everyone watches, and posts
every person's placing once, at the end, into a nullable column the `Grand` migration added - so the
M26 service would run on the new schema unchanged. The one-replica rule covers the lobbies too.

**Ratings, from M26.** OpenSkill's Weng-Lin Plackett-Luce model, in C# (`Ratings/OpenSkill.cs`),
checked against openskill.py itself. A ranked result is rated in the same database save that records
it, so a rating and its match cannot disagree. The top 100 is read whole and cached for a minute: one
query a minute at most, whatever the traffic, which matters on a database billed by the vCore-second.

**No environment fee.** Container Apps charges $0.10 an hour to manage an environment only when it
has a *dedicated* workload profile. This one has none: consumption only.

**Settings, and why.** 0.25 vCPU and 0.5 GiB, the smallest pairing: the service is I/O-bound.
Liveness and readiness probes on `/healthz`, which never touches the database, so a probe can
never keep SQL awake.

**Passed over:**

| Option | Why not |
|---|---|
| **AKS + Agones** | The textbook game-server platform, and the wrong size: a paid control plane (Standard tier) or a free one without an SLA, plus nodes running 24/7. Tens of dollars a month before a single match. Denied by the policy. |
| **App Service** | No scale to zero on an always-billed plan; the free tier sleeps but is not meant for production; no UDP either. |
| **Azure Functions** | Fine for the REST calls, but M26 needs a WebSocket for queue events and in-memory queues. Consumption Functions are stateless and short-lived. |
| **PlayFab** | Microsoft's own game backend (matchmaking, multiplayer servers). Would replace most of this build, and is the right call for a studio, but the point of this project is to learn Azure's building blocks, not a game-specific service. |

### Azure Container Instances: one game server per match

**What it is.** The simplest way to run a container in Azure: a "container group" with its own
CPU, memory and optionally a public IP, billed per second while running. No cluster.

**Why here.** It takes **UDP** on a public IP, starts in under a minute, and costs only while the
match runs. One group per match isolates matches from each other, and a crash takes down one.

**Measured** (M24 and M25): the server uses about 9% of a core and 178 MB during a match. A group
gets **1 vCPU and 1 GB** for headroom (a default, raisable to the policy's cap of 2 vCPU / 4 GB).
The image is 41 MB to pull, which matters because the pull is most of a cold start.
[BUILD.md](BUILD.md) records the cold start measured on Azure.

**Cost** (Azure's Retail Prices API, East US 2, Linux, 2026-11-19): **$0.0405 per vCPU-hour and
$0.00445 per GB-hour**, billed by the second. A 10-minute match on 1 vCPU / 1 GB is about
**$0.0075**, and a full 90-minute lifetime about **$0.07**.

**Hard caps** (decided): at most `max_servers` at once (4 in prod, 2 in dev; an admin can change it)
and a lifetime (90 minutes a joust). Past the cap a request reads "Servers busy." Past the
lifetime the server voids its match and quits. The janitor deletes anything 5 minutes past it,
whatever the server says.

### Azure SQL Database: the free offer

**What it is.** Microsoft's managed SQL Server. The **free offer**: each subscription may have **10
free databases**, each with **100,000 vCore-seconds of compute, 32 GB of data and 32 GB of backups
a month, for the life of the subscription**. They are serverless General Purpose (GP_S_Gen5_2), so
compute scales between 0.5 and 2 vCores, and the database **pauses when idle** and resumes on the
next connection.

**Why here** (decided over Cosmos DB): relational data (players, matches, the players in each match,
bans) with real joins and constraints. EF Core migrations give a schema history. Cosmos DB's free
tier (1,000 RU/s, 25 GB) is generous too, but a document store suits the leaderboard and match
history less well, and "SQL with EF Core" is the more transferable skill.

**Choices that keep it free:**
- `useFreeLimit = true` and `freeLimitExhaustionBehavior = AutoPause`: if a month's free compute
  runs out, the database **pauses until the next month** instead of billing. Set through `azapi`,
  because azurerm 5.14 has no argument for it.
- **Auto-pause after 60 minutes idle.** A paused database costs nothing for compute. Waking takes
  about a minute, which is why the server's report retries for two minutes and the service's
  connections retry through "database not available" (EF Core's execution strategy).
- **Nothing touches it while idle.** Health probes don't, the janitor doesn't, and leaderboards (M26)
  will be cached.
- Backups on **locally redundant** storage.

**The database is in Central US; everything else is in East US 2.** The plan put everything in
East US 2. At M25, Azure SQL refused this subscription there: "Provisioning is restricted in this
region". Free and trial subscriptions are often kept out of busy regions. SQL's capabilities API
(`GET .../providers/Microsoft.Sql/locations/<region>/capabilities`) showed it open in only Central
US, West US 3 and Canada Central of the regions tried, and the user chose **Central US**: 33 ms
from East US 2 (Azure's published median), in the US. It costs one cross-region round trip per
query, a few tens of milliseconds an API call and nothing during play, since game servers never
touch the database. Moving it back would be a new server and a copy of a small database, once a
support request ("Service and subscription limits") opens East US 2.

**The region is locked.** All free databases in a subscription share one region, fixed by the first
one made: Central US now, for dev as well as prod. The policy allows Central US for SQL alone.

**Schema** (`service/src/Qsj.Service/Data/QsjDb.cs`, migration `Initial`):

| Table | Holds |
|---|---|
| `Players` | SteamID (key), persona name, first and last seen, last build |
| `Bans` | who, why, by whom, when; lifted when and by whom (kept, never deleted) |
| `Matches` | id, mode, origin (test, casual, ranked), team size, build, state, the server's name and address, times, the result (reason, cause, winner, score, digest, seconds, world), and the two keys until it ends |
| `MatchPlayers` | each person in a match: their **side** (team) and seat, and their outcome |
| `ServerNotes` | what each server sent (ready, result), verbatim |
| `AdminActions` | every admin write: who, what, when |
| `Settings` | the queues' switches and the server caps |

Teams are stored from the start (a side per player), so 2v2 (M28) changes nothing here. Ratings
arrive with Ranked Joust (M26).

### Key Vault: two secrets

**What it holds:** the **Steam Web API key** (the service verifies players' Steam tickets with it)
and the **token-signing key** (for the service's own player tokens). Nothing else is a secret: every
other credential is a managed identity.

**How the service reads them.** At startup, with its managed identity, through the ASP.NET Core
configuration provider (`Azure.Extensions.AspNetCore.Configuration.Secrets`). A secret named
`Steam--WebApiKey` becomes the setting `Steam:WebApiKey`.

**Why not Terraform.** `tools/azure_secrets.sh` puts the secrets in, never Terraform, because
anything Terraform sets is written in plain text into its state file. The vault uses **RBAC**, not
access policies.

### Azure Container Registry, Basic

One registry for both environments, holding `qsj-service:<version>` and `qsj-server:<version>`.
**Basic is the one fixed cost** ($0.1666 a day, so about $5 a month), with no always-free tier.
One registry instead of one per environment halves it. Admin user disabled: everything pulls and
pushes with a managed identity.

### Log Analytics and Application Insights

One **Log Analytics workspace** per environment receives the Container Apps console logs (what the
service and jobs print) and **Application Insights** telemetry (requests, dependencies, exceptions,
sampled at 20%). The first 5 GB a month is free. The workspace has a **daily cap of 0.15 GB**, so a
logging bug can never ingest more than ~4.5 GB a month. Retention is 30 days, also free.

The game servers' logs are read with `az container logs` while their group exists. They are not
shipped anywhere (a default): a server lives minutes, and its result is already in SQL.

### Container Apps Jobs: migrate and janitor

- **migrate**, run by each deploy, applies EF Core migrations and makes the service's database user.
  It runs as the **migrate identity**, a member of the SQL admin group. The service never has that
  right (decided).
- **janitor**, on a schedule (`*/15 * * * *`), removes finished and expired game servers. It reads
  only container-group **tags** (`qsj-match`, `qsj-expires`), so a sweep never opens the database
  and never wakes it.

Jobs bill like apps, per second while running: a janitor run is a few seconds of 0.25 vCPU.

---

## 3. The cost model

What M25 costs to run, once the $200 trial credit is gone. A ceiling of **$10 a month** (decided)
is guarded by the budget and the policy.

| Item | Free grant | Expected use | Monthly cost |
|---|---|---|---|
| ACR Basic | none | always on | **~$5.00** |
| Container Apps (service) | 180k vCPU-s, 360k GiB-s, 2M requests | idle most of the time | $0 |
| Container Apps Jobs (janitor) | same grant | 2,880 runs × ~10 s × 0.25 vCPU ≈ 7,200 vCPU-s | $0 |
| Azure SQL free offer | 100k vCore-s, 32 GB | a few hours of play a week | $0 |
| Container Instances | none | ~$0.0075 a 10-minute match | ~$0.08 for 10 matches |
| Log Analytics + App Insights | 5 GB ingestion, 31 days | well under 1 GB | $0 |
| Key Vault | none | a handful of reads a day ($0.03 / 10k) | ~$0.00 |
| Storage (Terraform state) | none | KBs, versioned | ~$0.01 |
| Budgets, Policy, workbooks, managed identities, Entra apps | free | | $0 |
| **Total** | | | **~$5–6** |

`dev` is the same shape. Destroyed between uses, it costs nothing but a few minutes of compute when
it is up.

**What could break the budget, and what stops it:**
- **Expensive resources made by mistake** (a VM, AKS, a Premium SKU): **denied by policy** before
  they exist.
- **Runaway game servers**: the cap on servers at once, the lifetime, the janitor, and the policy's
  2 vCPU / 4 GB limit per container.
- **Runaway logging**: the workspace's daily cap.
- **SQL past its free grant**: it pauses rather than bills.
- **Anything else**: budget emails at 50%, 80% and 100% of $10, and when the forecast passes $10.

The **cost workbook** (Portal → Monitor → Workbooks → *QSJ costs*) shows month-to-date spend by
resource group, by service and by day, straight from Cost Management.

---

## 4. The security model

### Identities: who can do what

No passwords, connection-string secrets or registry credentials exist anywhere. Each workload signs
in as a **user-assigned managed identity**: an Entra ID identity that Azure hands tokens to inside
the resource it is attached to, which no human can sign in as.

| Identity | Used by | Allowed (and nothing else) |
|---|---|---|
| `id-qsj-<env>-service` | the service, the janitor job | AcrPull on the registry · Key Vault Secrets User on its environment's group · **Contributor on `rg-qsj-<env>-servers` only** · Managed Identity Operator on the pull identity (to attach it to servers) · read/write rows in SQL (a database user, not an admin) |
| `id-qsj-<env>-migrate` | the migrate job | AcrPull · member of the SQL admin group |
| `id-qsj-<env>-pull` | each game server | AcrPull |
| `id-qsj-gh-ci` | GitHub Actions `ci.yml` | Reader on `rg-qsj-shared`, `rg-qsj-dev`, `rg-qsj-dev-servers`, and on prod's Container Apps environment alone (dev runs in it) · Storage Blob Data Reader on the state |
| `id-qsj-gh-deploy` | GitHub Actions `deploy.yml` | Contributor on `rg-qsj-dev` and `rg-qsj-prod` · AcrPush · Storage Blob Data Contributor on the state · Reader on `rg-qsj-shared` · Managed Identity Operator on the service and migrate identities |
| you | Terraform's shared root, the scripts | Owner (you made the subscription) · Key Vault Secrets Officer on the env groups · the Admin app role · the SQL admin groups |

**The blast radius of each:**
- A compromised **service** can create and delete game servers and read and write rows. It cannot
  drop a table, touch the database server, read anything outside its group, or grant itself more.
- A compromised **deploy** workflow can change the environments' resources, but cannot grant roles,
  so it cannot escalate, and cannot touch the shared group, the policy or the budget.
- **CI** can read.

The roles are all granted by the **shared root**, which only a person applies. That is the point:
nothing automated can raise its own rights.

### GitHub Actions: OpenID Connect

A workflow asks GitHub for a short-lived **OIDC token** naming the repository, the branch and the
workflow file. Entra checks it against a **federated identity credential** on the managed identity
(issuer `token.actions.githubusercontent.com`, an exact subject), and swaps it for an Azure token.
**No secret is stored in GitHub.** The repository holds only variables: client ids, the tenant, the
subscription.

CI and deploy both run on `main`. GitHub's default subject (`repo:OWNER/REPO:ref:refs/heads/main`)
would give both the same identity, so the repository's subject template is **customised** to add
the workflow file:

```
repo:ShadowXCC/quickscope-jousting:ref:refs/heads/main:job_workflow_ref:ShadowXCC/quickscope-jousting/.github/workflows/deploy.yml@refs/heads/main
```

**Approving prod.** GitHub Free cannot hold a private repository's deployment for a reviewer
(required reviewers on private repositories need Enterprise), so **running the Deploy workflow is
the approval** (decided). A tag builds nothing in Azure on its own.

### Players: Steam, then the service's own token

1. The game asks Steam for a **Web API ticket** for the identity string `qsj`.
2. The service checks it with Steam's `ISteamUserAuth/AuthenticateUserTicket` (app 480, its key from
   Key Vault). Steam answers with the **SteamID**, which the service believes. It never takes the
   client's word for who they are. M23 proved that a 480 ticket verifies with an ordinary user key.
3. The service issues its own **JWT**: HS256, one hour, signed with the key from Key Vault. It is
   renewed by signing in with a fresh Steam ticket.

### Game servers: tickets and signatures

- **Join tickets** are JWTs signed with a **per-match key** that the server alone holds. A leaked
  key opens one match.
- Tickets are short-lived (two minutes to sit down), bound to one match, one account and one build.
- A server's **ready note and result** carry `X-QSJ-Signature: sha256=<HMAC of the body>` under the
  match's report key, so the service knows they come from that server and were not altered.
- The keys are deleted from SQL when the match ends.
- Three independent implementations agree on the formats: GDScript in the server, Python in the
  checks, and C# in the service. Each one's unit tests hold vectors made by another.

### Admins: Entra ID and an app role

The admin API wants an **Entra ID access token** for the `qsj-<env>-admin` app that carries the
**Admin app role**. The app requires assignment, so an account without the role cannot even get a
token for it. Two clients:
- **The CLI** (`tools/qsj_admin.sh --env prod ...`) asks `az` for the token. The Azure CLI is
  pre-authorised on the app, so there is no consent prompt.
- **The admin page** (`/admin/`) signs in with the **authorization code flow and PKCE**, as a
  single-page application with no client secret. It builds every value as text, never HTML, since
  persona names come from players. Its Content-Security-Policy allows scripts from itself only.

Every admin write is recorded in `AdminActions`.

### The network: what is open, and the trade-offs

| Path | Open to | Protected by |
|---|---|---|
| The service's HTTPS | the internet | TLS (Container Apps' certificate); sign-in by Steam or Entra; rate limits (10 sign-ins a minute an address, 60 calls a minute a player) |
| A game server's UDP 47910 | the internet, while the match lives | a signed, short-lived join ticket for that match; nothing else is accepted |
| SQL | **Azure's address space** ("Allow Azure services") | Entra sign-in only (no SQL logins); TLS |
| Key Vault, ACR, Storage | the internet (Azure endpoints) | Entra RBAC; storage has account keys **disabled** |

**The SQL trade-off.** Container Apps on the consumption plan has no fixed outbound IP, so the
firewall cannot name the service. The usual answers cost money: a VNet-integrated environment with
a private endpoint, or a NAT gateway (~$32 a month, and denied by the policy). "Allow Azure
services" lets any Azure customer's traffic reach the login prompt, and Entra-only authentication
is what keeps them out. For a hobby budget that is the accepted trade-off. With money, the answer is
a **private endpoint** and a VNet-integrated environment.

### Policy, as security too

Azure Policy's denials double as guard-rails against mistakes, by anyone or anything: no other
region (Central US for SQL alone), no expensive services, no big SKUs. See [§3](#3-the-cost-model) and
`deploy/terraform/shared/policy.tf`.

---

## 5. The code

| Path | What |
|---|---|
| `service/` | The C# service: `Qsj.Service` (ASP.NET Core minimal APIs, EF Core), unit tests, integration tests (Testcontainers + SQL Server). `.NET 10`, packages pinned in `Directory.Packages.props` and locked |
| `service/src/Qsj.Service/Servers/` | `Fleet` (matches and servers), `AciProvisioner` (Azure), `DockerProvisioner` (Compose), the janitor |
| `service/src/Qsj.Service/wwwroot/admin/` | The admin page |
| `deploy/service/Dockerfile` | The service's image: SDK stage, then a chiseled runtime (no shell, non-root) |
| `deploy/game-server/Dockerfile` | The game server's image (M24): distroless |
| `deploy/compose/compose.yaml` | The whole flow on one machine |
| `deploy/terraform/shared/` | Registry, groups, identities and their roles, Entra apps and groups, policy, budget, workbook |
| `deploy/terraform/env/` | One environment: logs, vault, SQL, Container Apps, jobs |
| `.github/workflows/` | `ci.yml`, `deploy.yml` |
| `tools/azure_*.sh`, `tools/qsj_admin.sh`, `tools/compose*.sh` | The scripts BUILD.md walks through |

---

## 6. If it had to grow

Short answers to "how would you scale this":
- **More players in the queue (M26+):** move the queue from memory into a store that several
  replicas can share (Azure Cache for Redis, or SQL with `UPDLOCK, READPAST` row claiming), then
  raise `max_replicas`. Container Apps scales on HTTP concurrency out of the box.
- **More matches:** raise the server cap. ACI's regional quota (vCPUs per subscription) is the
  next limit; past that, AKS with Agones, which is the game-server industry's answer, with node
  pools that scale to zero.
- **Faster match starts:** keep a small warm pool of servers that take orders after they start
  (the pull dominates a cold start). Or move to AKS, where nodes cache the image.
- **Players far from Virginia:** servers in more regions, chosen by ping. The free SQL offer's
  region lock doesn't matter to servers, which never touch the database.
- **The database:** off the free offer, onto serverless with a higher vCore ceiling; read replicas
  for leaderboards; a cache in front.
- **Security, with money:** a VNet-integrated Container Apps environment, private endpoints for SQL,
  Key Vault and the registry, and Front Door with a WAF in front of the service.
