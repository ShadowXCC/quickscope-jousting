# Quickscope Jousting on Azure: the study guide

The condensed version of [BUILD.md](BUILD.md), [ARCHITECTURE.md](ARCHITECTURE.md) and
[OPERATIONS.md](OPERATIONS.md): every Azure and DevOps idea this build touched, what it is in a
sentence, where it lives in this repository, and which Microsoft exam asks about it. Then talking
points for an interview, and short answers to "how would you scale this". Written at M27 (v0.27.0),
when the last online mode that needed new cloud pieces, the Grand Tourney, went in.

The role this is for is "a general role, combining both development and Cloud/DevOps"
([DESIGN.md, "Online play"](../DESIGN.md#online-play-m23-m28)), so the guide keeps both halves: the
C# service and how it talks to Azure, and the Terraform, pipelines and operations around it.

**The exams, in one line each:**

| Exam | What it is | What this build gives it |
|---|---|---|
| **AZ-900** Azure Fundamentals | Cloud concepts, the core services, pricing, governance | The whole shape, the cost model, Policy and budgets |
| **AZ-104** Azure Administrator | Identities, governance, storage, compute, networking, monitoring | RBAC, managed identities, resource groups, Container Instances, Log Analytics, backup |
| **AZ-204** Developing Solutions for Azure | Building apps on Azure services from code | The C# service: Container Apps, Azure SQL with EF Core, Key Vault, the ARM SDK, App Insights |
| **AZ-400** DevOps Engineer Expert | Pipelines, IaC, release strategy, security in the pipeline | GitHub Actions over OIDC, Terraform, environments, the approval by running a workflow |

---

## 1. The map

```
 Player (Godot)  ── HTTPS + WebSocket ──▶  Container Apps: the C# service (1 replica, scales to 0)
      │                                      queues · Grand Tourney lobbies · OpenSkill · records · admin
      │ ENet/UDP + a join ticket                 │ ARM SDK        │ EF Core (Entra auth)   │ managed identity
      ▼                                          ▼                ▼                         ▼
 Container Instances: one game server  ◀── create/delete    Azure SQL (free offer)     Key Vault
 per match or tourney (headless Godot)  ── signed result ──▶ (Central US)               (2 secrets)
 ACR Basic · Log Analytics + App Insights · Budgets · Policy · Terraform state in Storage
 GitHub Actions (OIDC) · Entra ID (admin app role) · Steam (identity tickets)
```

Everything is in **East US 2** except the database, which Azure refused there for this subscription
(ARCHITECTURE.md §2).

---

## 2. Every concept, mapped

Each row: the idea, in a sentence; where it lives here; the exams that ask about it.

### Fundamentals and governance

| Concept | In a sentence | Here | Exams |
|---|---|---|---|
| **Subscription, resource group, resource** | A subscription is the billing and quota boundary; a resource group is a folder of resources that live and die together | `rg-qsj-shared`, `rg-qsj-prod`, `rg-qsj-prod-servers` (BUILD.md §4-5) | 900, 104 |
| **Region and availability** | Where a resource physically runs; some services are not offered everywhere, or not to every subscription | SQL refused in East US 2, so Central US (DESIGN.md, Start M25) | 900, 104 |
| **Resource providers** | Each service family must be registered on a subscription before first use | Eleven registered by `tools/azure_bootstrap.sh` (14 min the first time) | 104 |
| **Quotas** | Per-subscription and per-region limits, some invisible until hit | One Container Apps environment in the whole subscription (DESIGN.md, Start M25) | 104 |
| **Azure Policy** | Rules evaluated on every create or update that can deny, audit or modify | Denies other regions, costly SKUs and unused services (`deploy/terraform/shared`) | 900, 104 |
| **Budgets and Cost Management** | Spend alerts by threshold or forecast; cost analysis by scope | `qsj-monthly`, $10, 50/80/100% and forecast; the *QSJ costs* workbook | 900, 104 |
| **Tags** | Key-value labels on resources, used for cost and automation | Game servers carry their match id and expiry; the janitor reads only tags | 104 |
| **Pricing models** | Pay-as-you-go, free grants, reserved; consumption plans bill per use | Container Apps consumption, SQL free offer, ACI per second (ARCHITECTURE.md §3) | 900 |

### Identity and security

| Concept | In a sentence | Here | Exams |
|---|---|---|---|
| **Entra ID (Azure AD)** | The directory of users, groups and app registrations Azure trusts | The admin app `qsj-prod-admin`, the SQL admin group | 900, 104, 204 |
| **RBAC** | Role assignments: a principal, a role, a scope | The service may create containers in `rg-qsj-prod-servers` and nowhere else | 104, 204 |
| **Managed identities** | An identity Azure gives a resource, so it signs in with no secret | The service to the registry, the vault and SQL; every workflow its own | 104, 204, 400 |
| **App roles and token validation** | An app registration declares roles; an API checks the role claim in the token | `Admin` role on `/v1/admin/*` (ARCHITECTURE.md §4) | 204 |
| **Key Vault** | Secrets, keys and certificates behind RBAC, with versions | The Steam Web API key and the token-signing key; set by script, never through Terraform | 104, 204 |
| **Entra authentication to SQL** | A database user mapped to an Entra principal; no passwords | The service's identity reads and writes; schema changes need the admin group | 104, 204 |
| **Security defaults / Conditional Access** | Tenant-wide sign-in rules (MFA and more) | Blocked a device-code sign-in mid-build; the browser sign-in works (BUILD.md §3) | 104 |
| **Signed tokens between services** | HMAC or asymmetric signatures prove who sent a message | Join tickets (HS256, a key per match), signed server reports | 204 |

### Compute

| Concept | In a sentence | Here | Exams |
|---|---|---|---|
| **Azure Container Apps** | Serverless containers on Kubernetes you never see: revisions, ingress, scale rules, scale to zero | The C# service, `min_replicas = 0`, `max_replicas = 1` because queues and lobbies are in memory | 204 |
| **Container Apps environment** | The boundary a set of apps share: network, logs, workload profiles | `cae-qsj-prod-eus2`; dev's app lives in it too (quota) | 204 |
| **Container Apps Jobs** | Run-to-completion containers, manual or on a schedule | The migration (each deploy) and the janitor (every 15 min) | 204 |
| **Azure Container Instances** | One container group, billed per second, no orchestrator | A game server per match or tourney, created and deleted by the service | 104, 204 |
| **UDP and public IPs** | ACI gives a group a public IP and any protocol; Container Apps ingress is HTTP or TCP only | Why game servers are ACI, not Container Apps (DESIGN.md, "What the platform can and cannot do") | 104 |
| **Cold start** | Time from "create" to "serving": image pull dominates | 31-45 s for a server; the draw is shown while it happens (Start M27) | 204 |
| **Azure Container Registry** | A private Docker registry, pulled with a managed identity | `acrqsj<suffix>`, Basic, the one fixed cost | 104, 204 |

### Data

| Concept | In a sentence | Here | Exams |
|---|---|---|---|
| **Azure SQL Database serverless** | vCores that scale with load and auto-pause when idle | The free offer: 100k vCore-s a month, pauses rather than bills | 900, 104, 204 |
| **EF Core migrations** | Schema changes as code, applied in order | `Initial`, `Ranked` (M26), `Grand` (M27, one nullable column), run by the migrate job | 204, 400 |
| **Backup and point-in-time restore** | Automatic backups; restore to a new database at a moment | OPERATIONS.md §7 | 104 |
| **Storage account for state** | Blob storage with versioning and locking | Terraform's remote state, made once by the bootstrap | 104, 400 |
| **Caching** | Keep hot reads out of the database | Leaderboards and settings cached in memory for 30 s, so a paused database stays paused | 204 |

### Monitoring

| Concept | In a sentence | Here | Exams |
|---|---|---|---|
| **Log Analytics workspace** | One store for logs from many resources, queried with KQL | Container console logs, the service's structured logs (OPERATIONS.md §2) | 104 |
| **Application Insights** | Requests, dependencies, exceptions, traces from the app itself | The service, through OpenTelemetry; its Failure Anomalies rule outlives a destroy | 204 |
| **Alerts and action groups** | Rules on metrics or logs that notify | Budget alerts; which paid alerts to add first (OPERATIONS.md §4) | 104 |
| **Health probes** | A path the platform calls to decide a replica is alive | `/healthz` | 204 |

### Infrastructure as code and delivery

| Concept | In a sentence | Here | Exams |
|---|---|---|---|
| **Terraform** | Declarative infrastructure: plan, then apply; state records what exists | `deploy/terraform/shared` and `env`, with `dev.tfvars` and `prod.tfvars` | 400 |
| **Remote state and locking** | State in shared storage, leased during an apply | The bootstrap's storage account | 400 |
| **Drift** | What exists differs from the code; the next plan wants to change it back | Azure rewriting SKUs; fixed by writing what Azure stores (DESIGN.md, Start M25) | 400 |
| **GitHub Actions** | Workflows on events: build, test, deploy | CI on main; Deploy prod by hand | 400 |
| **OIDC federation** | A workflow proves who it is to Entra with a short-lived token; no stored secret | A federated credential per workflow file (ARCHITECTURE.md §4) | 400 |
| **Environments and approvals** | Gate a deployment on a person | GitHub Free cannot hold a private repo's deploy for a reviewer, so running Deploy prod is the approval | 400 |
| **Release strategy** | Tag, build once, promote | A `vX.Y.Z` tag builds and tests; the release builds go on a GitHub Release | 400 |
| **Rollback** | Return to the last good revision and image | OPERATIONS.md §9: revisions and image tags | 400 |
| **Shift-left checks** | Tests before anything deploys | xunit unit tests, Testcontainers against real SQL Server, the gdUnit suite, `terraform plan` | 400 |

### Architecture patterns (AZ-204 and the interview)

| Pattern | Here |
|---|---|
| **Stateless front, state in a store** | Ratings and records in SQL; only the queues and lobbies are in memory, and the replica cap says so |
| **Async work behind a request** | The matchmaker and lobbies ask for a server and poll for its signed "ready", rather than block a request |
| **Idempotent writes** | A server's report is taken once; a retry after a lost answer is thanked, not counted twice |
| **The outbox in miniature** | A game server retries its signed report for half a minute before it quits |
| **Least privilege** | The service creates servers in one group; the database user cannot change the schema |
| **Defence in depth on cost** | Policy before, caps and lifetimes during, a janitor and a sweep after, budgets over all |

---

## 3. What each milestone added, in cloud terms

| Milestone | The cloud piece | The concept it teaches |
|---|---|---|
| M23 Steam | A Steam Web API ticket verified by a server | Delegated identity: trust a third party's token, then issue your own |
| M24 Dedicated server | A distroless container image of a headless game | Small images, cold starts, a process that reports and exits |
| M25 Service and Azure | Everything in §2 | IaC, managed identity, OIDC, serverless containers, serverless SQL |
| M26 Casual and Ranked | A WebSocket on Container Apps, an in-memory matchmaker, OpenSkill in SQL | Long-lived connections on serverless, why one replica, transactional rating updates |
| M27 Grand Tourney | Lobbies in memory, a 3-hour server, a placing column | Additive migrations, per-mode lifetimes, admin test paths that leave production switches alone |
| M28 2v2 | Parties and teams in the same in-memory matchmaker, a second ladder as rows, no migration | Designing a schema for the next feature up front (teams were stored from M25), feature flags that ride an existing switch, a reference implementation as the test oracle |

---

## 4. Talking points

Short, true stories from this build, each with what it shows.

1. **"The plan passed and the apply failed."** Azure SQL was closed to this subscription in East US 2,
   and only the create said so. Now the build starts with SQL's capabilities API, and the database
   sits in Central US, 33 ms away. *Shows:* regional capacity is a real constraint; check before you plan.
2. **"A policy that blocked everything by accident."** A rule comparing a CPU count to `2` failed for
   `1.0` vs `1` (Azure Policy will not order mixed types), and failing closed denied every server. A
   throwaway container group found it before the service did. *Shows:* test governance like code.
3. **"Why is the game server not in Container Apps?"** Its ingress is HTTP or TCP; the game is UDP.
   Container Instances takes any protocol on a public IP and bills per second. *Shows:* picking the
   service from the protocol, not the fashion.
4. **"No secrets in the pipeline."** Each workflow signs in to Azure with a federated credential bound
   to its own workflow file; there is nothing to rotate or leak. *Shows:* OIDC over stored service
   principal secrets.
5. **"The database that never wakes."** The janitor reads only container tags, the settings are cached
   for 30 s, and an idle service touches nothing, so the free-offer database pauses after ~25 minutes
   and costs nothing. *Shows:* designing reads around a serverless billing model.
6. **"Hiding a cold start."** A matchmade server is asked for during the 15 s accept prompt; a Grand
   Tourney's draw is shown while its server starts. The wait is still there, but it is spent on
   something. *Shows:* product thinking about infrastructure latency.
7. **"Two keys, one per match."** Each server gets a fresh ticket key and report key in secure
   environment variables, never in its orders or its image. A leaked key opens one match. *Shows:*
   blast radius as a design input.
8. **"A migration you could roll back past."** Every migration so far only adds tables or nullable
   columns, so the previous service still runs on the new schema. *Shows:* expand-and-contract.
9. **"The feature the schema was ready for."** M25 stored every match player with a side and a seat,
   and ratings as a row per ladder, though only 1v1 existed. 2v2 (M28) then added a second ladder as
   rows and needed no migration at all; the one thing the plan had not seen - a couch pair, one
   account in two chairs - was stored as one row with the seat "pair" rather than a key change.
   *Shows:* cheap foresight in a schema, and bending to a late fact without a migration.

---

## 5. "How would you scale this?"

The interview question, answered from this build (the fuller version is ARCHITECTURE.md §6).

- **More players queueing or in lobbies:** the queues and Grand Tourney lobbies are in memory, which is
  why the service runs one replica. Move them to a shared store - Azure Cache for Redis, or SQL rows
  claimed with `UPDLOCK, READPAST` - and the WebSocket to Azure Web PubSub or SignalR Service, then
  raise `max_replicas`; Container Apps scales on concurrent requests.
- **More matches at once:** raise the server cap; ACI's per-region vCPU quota is next. Past that, AKS
  with Agones, with node pools that scale to zero and nodes that cache the image.
- **Faster starts:** a small warm pool of servers that take their orders after they start (a Grand
  Tourney's lobby already knows its people before it asks), or AKS's cached images.
- **Players worldwide:** servers in several regions, picked by measured ping; the service and database
  can stay central, since servers never touch the database.
- **The database:** off the free offer to provisioned or a higher serverless ceiling; read replicas for
  the top 100; history archived to cheaper storage.
- **Reliability:** two replicas across zones once state is external; zone-redundant SQL; Front Door in
  front for failover.
- **Security, with money:** a VNet-integrated environment, private endpoints for SQL, Key Vault and the
  registry, Front Door with a WAF, Defender for Cloud.
- **Cost at scale:** reserved capacity or a savings plan for the steady part, and spot capacity
  (AKS spot node pools, or ACI's spot containers where offered) for servers that can be lost.

---

## 6. Self-test

Answer from this repository; each answer is in one of the four documents.

1. Why does the service run at most one replica, and what would change that?
2. What identity does the migrate job use, and why can the service's own not change the schema?
3. Where would you look first if players say "Server failed. Back in the lobby."?
4. What stops a forgotten game server from costing money for a week?
5. Why are secrets put into Key Vault by script rather than by Terraform?
6. How does a GitHub workflow get into Azure without a stored secret?
7. What made the database pause, and what would keep it awake by accident?
8. Which three things does Azure Policy deny here, and how do you prove the rule works?
9. A Grand Tourney lasts up to three hours. Which setting says so, and what happens at the limit?
10. What is the one fixed monthly cost, and what would remove it?
