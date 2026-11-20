# Quickscope Jousting on Azure: operations

Running the service day to day, once [BUILD.md](BUILD.md) has made it. Each task says **what it does,
what to expect, and how to check it**, and each Azure idea is explained where it first comes up.
Written at M26 (v0.26.0), when Casual and Ranked Joust opened and the service began holding players'
ratings and queues.

Why it is built this way: [ARCHITECTURE.md](ARCHITECTURE.md).

> **Why boxes** link back to the decisions in
> [DESIGN.md, "Online play"](../DESIGN.md#online-play-m23-m28).

The names below are prod's. dev's swap `prod` for `dev`. Names with a random suffix (the vault, the
SQL server, the registry) are printed by Terraform: `tools/tf.sh -chdir=deploy/terraform/env output`.

| What | Name | Group |
|---|---|---|
| The service (Container App) | `ca-qsj-prod-eus2` | `rg-qsj-prod` |
| Its environment | `cae-qsj-prod-eus2` | `rg-qsj-prod` |
| Migrate and janitor (Container Apps Jobs) | `caj-qsj-prod-migrate`, `caj-qsj-prod-janitor` | `rg-qsj-prod` |
| Logs (Log Analytics) and telemetry (Application Insights) | `log-qsj-prod-eus2`, `appi-qsj-prod-eus2` | `rg-qsj-prod` |
| Secrets (Key Vault) | `kv-qsj-prod-<suffix>` | `rg-qsj-prod` |
| Database server and database | `sql-qsj-prod-cus-<suffix>`, `qsj` (Central US) | `rg-qsj-prod` |
| Game servers (Container Instances) | `qsj-m-<match id>` | `rg-qsj-prod-servers` |
| Registry, budget, policy, cost workbook | `acrqsj<suffix>`, `qsj-monthly`, ..., "QSJ costs" | `rg-qsj-shared` |

Sign in first: `tools/az.sh login` (a browser page, as BUILD.md §3 explains).

---

## 1. Is it up?

```bash
curl -s https://ca-qsj-prod-eus2.<...>.azurecontainerapps.io/healthz      # ok
curl -s https://ca-qsj-prod-eus2.<...>.azurecontainerapps.io/v1/status    # build, min_build, the queues
```

`/healthz` never touches the database. `/v1/status` does (it reads the queue switches, cached for
30 s), so it is also the way to **wake** the database on purpose.

**What to expect from cold.** The service scales to zero replicas when nobody calls it, and the free
database pauses about an hour after its last query. From fully idle, M25 measured about **60 s** for a
replica to start and **75 s** more for the database to resume. The game hides most of it: opening
Multiplayer pings `/healthz` (the replica starts), and opening CASUAL or RANKED signs in (the database
wakes), reading "Waking the lists…" meanwhile.

> **Why** wake in two steps: settled at Start M26. A warm replica all month would use about
> 650,000 vCPU-seconds, more than the 180,000 free; and every needless database wake spends the free
> offer's vCore-seconds (§8).

**Check** how many replicas are running and which revision:

```bash
tools/az.sh containerapp replica list -n ca-qsj-prod-eus2 -g rg-qsj-prod -o table
tools/az.sh containerapp revision list -n ca-qsj-prod-eus2 -g rg-qsj-prod -o table
```

A **revision** is an immutable snapshot of the app's settings and image; a **replica** is a running
copy of one. The app runs in single-revision mode with **at most one replica** (§5 says why), so there
is one or none.

---

## 2. Logs

Three places, each for a different question.

**What the service is saying now** (its console, live):

```bash
tools/az.sh containerapp logs show -n ca-qsj-prod-eus2 -g rg-qsj-prod --follow --tail 50
```

Useful lines are written whole and plain: `{SteamId} queues for casual+ranked`, `f-12: ranked A vs B`,
`f-12 is off to m-... at 20.1.2.3:47910`, `Match m-... complete: 5-3`, `Sweep: voided ..., removed ...`.

**What it said before** (Log Analytics, kept 30 days). Log Analytics is a database of log records you
query in **KQL**, Kusto Query Language: a table, then a pipe of filters.

```bash
WS=$(tools/az.sh monitor log-analytics workspace show -g rg-qsj-prod -n log-qsj-prod-eus2 --query customerId -o tsv)
tools/az.sh monitor log-analytics query -w "$WS" --analytics-query '
  ContainerAppConsoleLogs_CL
  | where ContainerAppName_s == "ca-qsj-prod-eus2" and Log_s has "failed"
  | project TimeGenerated, Log_s | order by TimeGenerated desc | take 50' -o table
```

The jobs' output is in the same table under their own names (`caj-qsj-prod-migrate`, `...-janitor`).
The workspace has a **daily cap of 0.15 GB**: a logging bug can stop the day's logs, never run up a bill.

**How requests went** (Application Insights). Requests, their durations and failures, the calls the
service made (SQL, Container Instances, Steam), and exceptions, sampled at 20%. In the portal:
`appi-qsj-prod-eus2` › *Failures* and *Performance*. The same data answers KQL in its own tables:

```kusto
requests | where timestamp > ago(1d) | summarize count(), avg(duration) by name, resultCode | order by count_ desc
```

The queue's WebSocket shows as one long request per connection (`GET /v1/queue`), which is expected.

**A game server's own log** lives only as long as its container group:

```bash
tools/az.sh container list -g rg-qsj-prod-servers -o table
tools/az.sh container logs -g rg-qsj-prod-servers -n qsj-m-<id>
```

Its first line is a harmless `ERROR: Cannot create pipe` (Godot asking for a shell the image does not
have; DESIGN.md, M24's findings). The lines that matter start `[dedicated]`, `[report]`, `[ready]` and,
from M26, `[rematch]`.

---

## 3. The queues, the ladder and bans (M26)

Everything here is on the admin page (`<service url>/admin/`, an Entra sign-in with the Admin role) and
in the CLI, `tools/qsj_admin.sh --env prod <command>`.

| Task | CLI | What happens |
|---|---|---|
| See who is waiting, and every open accept prompt | `waiting` | From the matchmaker's memory, now |
| Close a queue with a line players read | `queue ranked close "Ranked rests tonight."` | Waiting players are taken out with that line within a tick; FIND A JOUST greys |
| Open it again | `queue ranked open` | |
| Ban someone | `ban 7656119... "Abuse in quick-chat."` | Their next sign-in is refused; if queued, they are taken out at once with "Banned. Abuse in quick-chat."; they drop off the top 100 within its minute's cache |
| Lift it | `unban 7656119...` | The row stays, with who lifted it |
| A player's hidden rating | `player 7656119...` | mu, sigma, games, and the standing it makes |
| Server caps | `caps 6 5400` | At most 6 servers at once, a joust lives 90 min at most |

**The queue is in memory.** A restart of the service (a deploy, a crash, scaling to zero) empties it.
Every queued client is still connected when the replica goes, so it sees its socket drop, reconnects
in 3 s (waking a new replica), and the player presses FIND A JOUST again. Matches already riding are
untouched: their servers report to the service whenever it is back.

**Ratings** are OpenSkill's Plackett-Luce model with openskill.py's defaults (Ratings/OpenSkill.cs,
checked against openskill.py itself by the tests and by `tools/queue_check.sh`). The ladder's steps are
2.5 points of the cautious estimate (mu − 3σ) from −5; Champion starts at 32.5 and shows its place.
Changing either is a code change and a deploy, not a setting, and moves everyone's shown tier at once,
so do it rarely and say so.

> **Why** win or loss only, no cooldown on a decline, both queues at once, ranked first to 5:
> settled at Start M26.

**A rating that is wrong.** There is no admin "reset": a rating is history, and every match player row
keeps the rating either side of it. If one must be corrected, do it in SQL as the admin group (§6), with
the row before and after noted in the audit by hand.

### The Grand Tourney (M27)

| Task | CLI | What happens |
|---|---|---|
| Open it | `queue grand open` | FIND A TOURNEY, OPEN A LOBBY and JOIN BY CODE light within the settings' 30 s cache |
| Close it with a line | `queue grand close "The lists are being mown."` | Every open lobby is emptied with that line within a tick; lobbies already drawn ride on |
| See the lobbies | `lobbies` (the admin page's Queues tab too) | Each lobby, public or private (with its code), its grade, who is in it and ready, and its server once drawn |
| Ride one as a test, queues closed | `start STEAMID STEAMID --mode grand --grade fair` | A tourney server for those accounts and their tickets: what `tools/azure_check.sh` section 8 rides |

**What to expect.** A lobby lives in the service's memory, as the queues do: a restart empties it and
its people find or open one again. Once everyone is ready the draw is made and a server asked for; the
lobby is gone the moment the server says it listens and its people are sent their tickets. A tourney's
server lives up to 3 hours (`Servers:TourneyLifetimeSec`) and lingers 2 minutes after its ceremony.

**Check:** `match MATCH` for a tourney shows each person's `placing` and `outcome` ("placed", or "left"
for a dropout a knight rode for, with that `knight`). Only lobbies' tourneys count in the online record
on the players' pages; a test server's never do.

> **Why** a tourney is casual and never rates anyone, and why a dropout's knight is never handed the
> place back: decided at planning; the rest settled at Start M27.

### 2v2 (M28)

| Task | CLI | What happens |
|---|---|---|
| Open or close it | `queue casual open`, `queue ranked close "..."` | 2v2 rides its mode's switch: there is none of its own |
| See who waits, and how | `waiting` | Each waiting player's queues (`casual_2v2`, `ranked_2v2`), their seat pick (`role`), their party's code and a couch pair's second player's name |
| A player's 2v2 rating | `player STEAMID` | `ranked_2v2` beside `ranked`: the two ladders never touch |
| Ride one as a test, queues closed | `start A B C D --team 2 --wins 1` | A 2v2 server, A and B against C and D, each primary first: what `tools/azure_check.sh` section 9 rides |

**What to expect.** Parties live in the service's memory with the queues: a restart empties them, and
pairs form again by their codes. A party keeps a member's place for the queue's 20 s grace while their
connection is gone, and its other member is told "Your partner left." after that. A 2v2's match record
holds one row an account: a couch pair is one row with the seat `pair`, and a knight second is not a
row at all (its tier is in the server's orders, and its log says which knight rode).

**A ranked 2v2's stayer.** When a partner leaves and the side loses, the stayer's rating does not move
and the match is not counted towards their games: their match row has no rating either side
(`mu_before` null). That is the rule, not a fault (settled at Start M28).

---

## 4. Alerts

What tells you something is wrong without looking:

- **Budget emails** (`qsj-monthly`, $10 a month): at 50%, 80% and 100% of actual spend and at 100% of
  forecast, to the address in the gitignored `budget.auto.tfvars`. Azure computes cost about once a
  day, so these are hours late, never minutes.
- **Application Insights' Failure Anomalies**: a free "smart detection" rule Azure adds by itself,
  emailing when the failure rate jumps against its learned normal. It is outside Terraform;
  `tools/azure_destroy.sh` removes it.

What does **not** alert, on purpose: a metric alert rule costs about $0.10 a month per signal, which
the $10 ceiling could afford, but each is something more to own. The ones worth adding first, if the
game gets players:

| Signal | Rule |
|---|---|
| Matches voided because a server never came up | log alert on `server never came up` in `ContainerAppConsoleLogs_CL`, more than 3 in an hour |
| The queue's servers busy | log alert on `Servers busy` |
| The database out of free vCore-seconds | metric alert on the database's free amount remaining (§8), below 10% |

Each is a few lines of `azurerm_monitor_scheduled_query_rules_alert_v2` or `azurerm_monitor_metric_alert`
in `deploy/terraform/env`, sending to an `azurerm_monitor_action_group` with the same email.

---

## 5. Scaling

**The service: one replica, and why.** The queues and the accept prompts are in the service's memory.
Two replicas would be two queues that never see each other, so `max_replicas = 1` is a correctness
rule, not a cost one. What one 0.25 vCPU replica can carry is far beyond this game's need: the
matchmaker ticks twice a second over a list of waiting players.

To go past one replica, the queue's state moves out of memory first:
- into **Azure Cache for Redis** (sorted sets for the ranked window, pub/sub for the prompts), the
  usual answer, and not free; or
- into **SQL** with a lease so one replica at a time runs the matchmaker, the others only holding
  WebSockets.
Then raise `max_replicas` and add an HTTP scale rule on concurrent requests.

**Game servers** scale by count, one container group per match, up to the **cap** (§3, `caps`). At the
cap the queue tells both players "Servers busy. Waiting…" and asks again every 5 s. Each server is 1 vCPU
and 1 GB (measured at M24: 9% of a core and 178 MB during a match); the policy refuses bigger sizes.

**The database** is serverless General Purpose, 2 vCores at most, 0.5 at least, paused when idle. More
than that leaves the free offer.

---

## 6. Secrets and keys

| What | Where | Rotate |
|---|---|---|
| Steam Web API key | Key Vault, `Steam--WebApiKey` | Put the new key in `.secrets/steam_web_api_key`, then `ROTATE=steam tools/azure_secrets.sh prod`; the service restarts and reads it |
| Token-signing key | Key Vault, `Tokens--SigningKey` | `ROTATE=token tools/azure_secrets.sh prod`. Every player token stops working at once; the game signs in again by itself on the next refused call (a 401, or a socket that never opens), which costs each player one "Waking the lists…" |
| Per-match ticket and report keys | Made by the service for each server, in the container's secure environment | Never: each opens one match and is dropped when its server is gone |
| GitHub to Azure | No secret: OpenID Connect federation | Nothing to rotate; the trust is the federated credential's subject |
| SQL | No passwords on Azure: Entra users only | The admin group's membership, in Entra |

**Key Vault** keeps deleted secrets for 7 days (soft delete), so a deleted name cannot be reused at
once: `tools/az.sh keyvault secret purge` frees it, or restore it with `... secret recover`.

**Signing in to SQL as an admin** (to look, or to correct a row): you must be in `qsj-prod-sql-admins`,
and your address must be allowed through the server's firewall for the session:

```bash
tools/az.sh sql server firewall-rule create -g rg-qsj-prod -s <server> -n me-now --start-ip-address <you> --end-ip-address <you>
# ... connect with an Entra token (Azure Data Studio, or sqlcmd -G) ...
tools/az.sh sql server firewall-rule delete -g rg-qsj-prod -s <server> -n me-now
```

---

## 7. Backup and restore

**Backups are automatic.** Azure SQL takes full, differential and log backups by itself and keeps
**point-in-time restore** for 7 days, in locally redundant storage (`requestedBackupStorageRedundancy
= "Local"`, the cheapest; the data survives a disk, not a datacentre). Nothing to schedule.

**Restore** never overwrites the database: it makes a new one from a moment in the last week.

```bash
tools/az.sh sql db restore -g rg-qsj-prod -s <server> -n qsj --dest-name qsj-restored \
    --time "2026-11-20T18:00:00Z"
```

**What to expect:** minutes. The restored copy is an ordinary database, so it **bills** while it exists
unless it is made on the free offer, which only one database per region may use. So restore, look at
or copy what was lost, and delete the copy the same day:

```bash
tools/az.sh sql db delete -g rg-qsj-prod -s <server> -n qsj-restored --yes
```

To replace the live database with a restored one would be: restore, stop the service, rename (`az sql
db rename`), restart it. Matches riding meanwhile report into the new one when it is back.

**A copy off Azure** (a `.bacpac` of schema and data) needs a storage account to export into; there is
none in prod today, on purpose. On Compose, `docker exec qsj-sql-1 ... BACKUP DATABASE` is enough.

---

## 8. What it costs

- **The cost workbook**, "QSJ costs" in `rg-qsj-shared`: spend by resource group and by service, this
  month and by day. Cost data lags about a day.
- **The free grants** reset monthly: Container Apps 180,000 vCPU-s and 360,000 GiB-s; Log Analytics 5 GB;
  the SQL free offer 100,000 vCore-s and 32 GB.
- **The database's free amount** is on its Overview page in the portal. When it is spent, the database
  **pauses until the month turns** (`freeLimitExhaustionBehavior = AutoPause`), the service's sign-ins
  fail, and the game reads "The lists aren't answering." That is the guard: nothing bills.

```bash
tools/az.sh sql db show -g rg-qsj-prod -s <server> -n qsj \
    --query "{status:status, free:useFreeLimit, whenSpent:freeLimitExhaustionBehavior, minCores:minCapacity}"
```

**What uses it up.** Every wake costs at least the time until the database pauses again, at its
minimum of 0.5 vCore: about 0.5 × 3,600 = 1,800 vCore-seconds if it pauses an hour after the last
query. A month's 100,000 is therefore about **55 wakes** at the minimum. M25 saw it pause after about
25 minutes, which doubles that. This is why nothing in the game or the service touches the database
while idle: the janitor reads tags only, the matchmaker reads settings only while someone is queued.

The one fixed cost is the **registry**, ACR Basic, about $0.17 a day.

---

## 9. Deploying, and rolling back

**A release** is a `vX.Y.Z` tag. CI builds and tests it; nothing deploys until someone runs **Deploy
prod** (the button in GitHub's Actions tab, or `tools/gh.sh workflow run deploy.yml -f env=prod -f
version=vX.Y.Z`). Running it is the approval (BUILD.md §9).

It pushes both images, applies Terraform with the new tag, runs the **migrate** job, and smoke-tests.
A schema change therefore lands before the new service takes traffic.

**The build gate.** The service's `Game:Build` is the version deployed, and `Game:MinBuild` the same,
so a deploy turns away every older game at sign-in ("Update the game.") and a newer one at the queue
("Servers are on X."). Players on the previous release must update, which is the point: a queue pairs
only one build, and a server refuses tickets from another.

**Roll back the service** to the previous version by deploying it again: run Deploy prod with
`version=v<previous>`. The previous images are still in the registry under their tags.

**The schema does not roll back by itself.** EF Core migrations go forward. M26's (`Ranked`) only adds a
table and nullable columns, so the M25 service runs happily on the M26 schema and a rollback needs
nothing else. A migration that renamed or dropped something would need its `Down` run by hand, as the
admin group, which is a reason to write migrations additive first.

---

## 10. Turning it off

```bash
YES=1 tools/azure_destroy.sh dev                 # dev, any time
CONFIRM=prod tools/azure_destroy.sh prod         # prod: everything in rg-qsj-prod and its servers group
```

It stops every game server, destroys the environment's Terraform, and removes the Failure Anomalies
rule Application Insights made for itself. The shared root (registry, identities, policy, budget)
stays; `tools/tf.sh -chdir=deploy/terraform/shared destroy` takes it, and the state storage account is
the last thing, deleted by hand in `rg-qsj-shared`.

Nothing is left billing once `rg-qsj-shared` is gone. The Azure account itself stays open.

---

## 11. When something goes wrong

| Players see | Look at | Usually |
|---|---|---|
| "Waking the lists…" for minutes | `/healthz`, then `/v1/status` | Cold start (up to ~2 min 15 s). Longer: the replica failing to start, see §2's console log |
| "The lists aren't answering." | `/v1/status`; the database's status | The database's free amount spent (§8), or the service down |
| "Steam sign-in failed." | the console log's `A Steam sign-in was refused` | The Web API key revoked or rotated (§6), or Steam's Web API down |
| "Servers busy. Waiting…" | `qsj_admin.sh servers`, `caps` | At the cap; raise it, or sweep dead servers with `sweep` |
| "Server failed. Back in queue." | `qsj_admin.sh matches`, the console log | Container Instances refused (quota, policy) or the image would not pull |
| "Server lost. Match void." | the server's log if it still exists; `match <id>` | The container died; the sweep voids it within 5 min |
| A ranked result that did not move ratings | `match <id>`: reason and the players' outcomes | A void moves nothing, by design; only `complete` or `forfeit` with a winner rates |
