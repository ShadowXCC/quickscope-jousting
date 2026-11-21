# Changes

## 0.29.0 - M29: first person (2026-11-20)

Riding is first person now, scoped or not, with a CS-style crosshair at the centre. Planned in 27
questions at 0.28.1; settled in seven more at Start M29.

**New**
- **First person.** You ride in your knight's eyes. Scoping in is a zoom and nothing else: the
  centre of the screen is where the round goes, at the hip and through the glass.
- **The crosshair**: four lines at the centre, in CS green, whose gap opens with the cone and the
  sway. It dims while the bolt cycles or the chamber is empty. A second gets a dot.
- **Your hands**: the M200 in steel gauntlets, wearing your camo, at the hip. It comes up to the eye
  as you scope, bobs with the gait and works the bolt.
- **Other riders** hold the rifle at the hip and shoulder it as they scope; their arms follow it and
  their chests turn half the aim. An arm only takes a round that would have missed the body, so
  arms held in front of the chest or face never turn a hit into a graze.
- **The second's plate** moves on the riding keys now (W/S up and down, A/D across), so a second can
  watch the enemy while covering. It has a vision slit and a tinted window across the top, clearer
  at night. Bots steer it the same way.
- **The killcam**: the killer's eyes up to the trigger, then a bullet cam down the round's line,
  slowing into slow motion for the hit. If you were the one killed, your view falls with your body
  first.
- **Spectating** is a rider's eyes. **V** (pad **Y**) toggles a chase camera. A dead 2v2 rider rides
  along in their teammate's eyes.
- **Couch split**: top and bottom by default, keeping the full screen's width; side by side is a
  setting.
- **Settings** (`settings.json` version 4):
  - Mouse aim on Counter-Strike's scale: type in your CS number. Your old value is divided by 22, so
    your aim feels the same (12 becomes 0.55).
  - Mouse DPI, for a cm/360 readout.
  - Scoped sensitivity.
  - **CROSSHAIR**, a page of its own: four presets (Herald, Pinprick, Lancer, Banner), then colour,
    length, thickness, gap, dot, outline and dynamic/static, with a live preview.
  - Display gains viewmodel bob, viewmodel field of view (50-90°, default 68) and the couch split.

**Changed**
- Every shot leaves from the eye (2.85 m), hip or scoped. It used to leave a sight at chest height,
  or 2.70 m for a 2v2 primary over its second.
- You can look 85° up and down (was 30° down, 25° up).
- The turn at the end of each pass eases in and out over the same 1.2 s.
- A click fires where the crosshair is on that frame. The view no longer trails the mouse by two
  ticks.
- Aim magnetism is for pads only. It had pulled mouse aim too since M2.
- A new round starts looking straight ahead.
- Reduced flashing and shake also drops the lean's camera roll, and turns the death fall into a fade.

**Fixed**
- The Grand Crown's eight points were drawn inside out, so from outside only the band showed.
- The first frame of every killcam was drawn from the middle of the world.
- After a host migration, a plate ripped away (or a rider killed) before the last snapshot came back
  whole: the new host's clock starts at zero, and the tick moved to a negative number, which means
  "never". Since M9; found when M29's shots broke both seconds' plates before a handover.
- `tools/screenshot.sh`, `pageant_check` and `purse_check` counted their matches in your real
  practice record. They write their own files under `user://tests/` now.

**For developers**
- Sim: `RifleTuning.sight_offset` is the eye; `sight_offset_raised` and `Mount.sight_is_raised_at`
  retired. `Hitboxes.carry`, `arms_for` (two capsules an arm) and `twist_for` pose the rifle carrier,
  and the rewind feeds them (`SeatSample.has_rifle`). `Rider._advance_shield` reads throttle and
  strafe; `clamped_aim_at` no longer widens for a plate. `Mount._advance_wheel` is eased
  (`wheel_turned`, `wheel_time`). `MatchSim.fire(rider, aim)` takes the aim drawn.
- Client: `CameraRig` is an eye (chase mode kept, `orbit_at`); `LocalPlayer.view_aim`;
  `scripts/client/viewmodel.gd` (layers 14-15); `scripts/client/bullet_cam.gd`; the crosshair in
  `scope_overlay.gdshader`; `CrosshairPage`; the `view_toggle` action. The generated knight splits
  into torso, legs, upper arm, forearm and spyglass.
- `tools/fp_check.sh` is the done-when, in seven sections. `tools/fp_shots.sh` takes the pictures.
  `tools/shot_check.sh` takes `DRAWN=1`: the simulated aim a degree off, the shot along the drawn one.
- Players on 0.28 must update: the eye moves every shot's origin, so a 0.28 client and a 0.29
  server disagree.

## 0.28.1 - M29 planned: first person (2026-11-20)

A design session, not a build. No code changed. What changed is the plan:
- In `docs/DESIGN.md`:
  - a new section, First person;
  - five amended locked decisions (Camera, Quickscope, 2v2 seating, Splitscreen, Settings), and notes on the rifle, the primary's sight and the second's plate;
  - an M29 milestone row, and five new risks.
- In `docs/UI_FLOW.md`: the Tinkerer's new rows and its Crosshair page, the spectator's eyes and chase toggle, the new killcam, and M29's checks.

Asked as 27 questions over 7 rounds.

**Why**
- TODO.md asks for first person while unscoped, with standard CS/CoD crosshair aiming.
- Today the riding view is a chase camera 7.8 m behind the rider, so the hip cross floats about 26° off centre and the view steps at 60 Hz, two ticks behind the mouse.

**The shape**
- **First person, scoped or not.** A dynamic CoD-style cross at the centre, dimmed while the rifle can't fire.
- **Every shot leaves from the eye.** The sight moves up from the chest, so the crosshair is the shot line and scoping in is a zoom.
- **The view turns every frame,** and a shot fires along the aim drawn.
- **Magnetism for pads only.** The 6° hip cone and the scope's timings are unchanged.
- **The rifle in gauntleted hands,** shouldered as the scope comes up. Other riders shoulder theirs too, and their arm hitboxes follow.
- **The second steers its plate on its riding keys.** The plate gains a vision slit and a tinted window, clearer at night.
- **The killer's eyes, then a bullet cam.** Your view falls with you first. Spectators ride along in a rider's eyes, with a chase toggle.
- **The wheel is eased;** pitch widens to ±85°.
- **The couch splits top and bottom by default.**
- **New settings:** a crosshair editor, Counter-Strike's sensitivity scale, scoped sensitivity, and viewmodel options.

## 0.28.0 - M28: 2v2 online (2026-11-20)

2v2 comes to Casual Joust, Ranked Joust and the Grand Tourney: duos by a party code, solos paired
by the seat they ask for, couch pairs in casual, and a knight second for a solo nobody joins.
Settled in twelve questions over three rounds.

**New**
- **Size** on CASUAL JOUST and RANKED JOUST: 1v1, 2v2, or Either (both queues at once, for a solo).
  At 2v2 a solo picks a **Seat**: Either, Primary or Second, kept for 30 s, then whoever is free.
- **Your partner**: **INVITE A PARTNER** opens a party under a code ("K7QM-2XA9") and sends it by
  Steam; **JOIN BY CODE** takes a friend's. Paired, either of you queues or cancels for both, and
  **SWAP** changes who rides primary. A duo waits 30 s for another duo, then takes two solos.
- **A couch pair** (casual only): a second pad presses A on the casual page at 2v2 and rides second,
  on the same account, under their own profile's name. Ranked says "Ranked needs a Steam account
  each."
- **A knight second**: in casual, a solo nobody joins in 60 s gets one ("No partner yet. A knight
  rides second in 0:18."), in the seat they did not pick. Two lone solos face each other that way.
  Ranked waits for people.
- **The 2v2 ladder**: its own rating, five placements, tiers and top 100. A ranked 2v2 is first to 5
  and a casual one first to 3, as in 1v1. Leave a ranked 2v2 and your partner rides on short; their
  loss doesn't count ("Partner left. No loss.").
- **The Grand Tourney in 2v2**: Size on its page, a 2v2 public lobby, or TEAMS for a private leader.
  Eight teams: duos, couch pairs, solos paired by seat, and a knight beside an odd one. A teammate
  who drops is replaced in their own chair; a team with nobody left is knights', rolled.
- **The prompt** names your seat and partner: "With Ser Bo · you ride second".
- **Discord**: "In the 2v2 queue", "Casual 2v2 · Rain, dusk", "Ranked 2v2 · Knight II · Rain, dusk".

**Fixed**
- In 2v2 the first kill played its killcam while the round went on, hiding the live riders for
  2.8 s mid-charge (seen at 0.18.3). Now a mid-round killcam plays only for the player who died, and
  only when nobody else at that machine still rides. The round's last kill plays for everyone.

**For admins**
- A player's record shows the 2v2 ladder beside the 1v1 (`ranked_2v2`), and every match its team size.
- The 2v2 queues open and close with their mode: `queue casual open` opens casual 2v2 too.

**For developers**
- Service: `Queue/TwoVTwo.cs` (parties; teams by role; knight seconds; couch pairs; mean-mu windows),
  four queues (`casual`, `ranked`, `casual_2v2`, `ranked_2v2`), a 2v2 table in the orders (a seat's
  `slot` and `name` for a couch pair, `knights` for knight seconds), `Rating.Ranked2v2` and the spared
  stayer in `RankedBoard`, `/v1/ranked/top?ladder=2v2`, `/v1/history?team=2`, and the Grand lobbies'
  teams (`GrandSpec.Places`, `Orders.Entrant` team/seat/guest). No migration.
- Game: `Online` (party, role, couch, the 2v2 ladder), `QueuePage` (Size, Seat, Your partner, the
  couch roster), `ServerOrders` (knights, slots), `MatchSim.seat_people`/`seat_tourney` with a couch
  pair's two chairs on one token, `Tourney` 2v2 Grand teams (`mate`, `guest`, `seat`, `left`),
  `Killcam.ends_round_on`/`only_the_dead`, party invites in `SteamLink` ("+qsj_party CODE").
- `tools/team_queue_check.sh` is the done-when (Compose); `tools/team_shots.sh` takes the pictures;
  `tools/openskill_ref.py --replay` takes a "spared" list, and its vectors have 2v2 cases.
- Players on 0.27 must update: the service and its servers move to 0.28.0 with it.

## 0.27.0 - M27: the Grand Tourney (2026-11-20)

The GRAND TOURNEY is open: an online tourney of eight, people and knights, on one server while
everyone watches. Settled in eight questions over two rounds.

**New**
- **GRAND TOURNEY** on The Lists, third. **FIND A TOURNEY** joins a public lobby; **OPEN A LOBBY**
  makes a private one with a code ("K7QM-2XA9") to share, and **INVITE A FRIEND** sends it by Steam.
  **JOIN BY CODE** takes a friend's.
- **The lobby**: eight places, people and "A knight rides here", each person's ready mark and tier,
  and the rules. Everyone ready (two or more) starts the draw at once; knights fill every empty place.
  A public lobby removes anyone still unready 60 s after the rest ("Ready in 0:42 or be removed").
- **A public tourney** is best of 3 with a best-of-5 final and no third-place match, everything rolled,
  the day going by. Its knights' grade comes from the middle person's ranked tier (County for the
  unranked). **A private lobby's leader** sets the single-player setup's rows: grade, final, third
  place, season, weather, hour, landscape, terrain, ammo and rounds a pass.
- **The draw is shown while the server starts**, then the tourney's own pages: the bracket, the
  Reckoning after each match, and the bracket again. The next match's riders press READY; whoever is
  still unready rides 30 s later. Everyone else watches.
- **People are seeded apart**, into different quarters, so they meet as late as possible.
- **Drop out** and you have 60 s to come back; then a knight of the tourney's grade rides your place
  for the rest, and you keep the placing you had reached. A match left to two knights is rolled.
- **Knocked out:** SPECTATE to the ceremony, or LEAVE; you keep your placing either way.
- **The end:** the final bracket, your road, the ceremony - the Grand Crown rises over the champion -
  and the spoils.
- **Its own record**, online and on this machine: entries, wins and the best placing (the page's
  RECORD tab, and HISTORY). It never moves a rating.
- **Rewards:** the titles **Grand Champion** (win one), **So Close** (runner-up once) and **Bracket
  Tourist** (enter ten); **Laurel and Laurelled**, a horse and rifle pair, for a first win; and **the
  Grand Crown**, on a shelf row of its own in the Armory.
- **Discord:** "In a Grand Tourney lobby (3/8)", "Grand Tourney · Semi-final · Rain, dusk",
  "Watching the Grand Tourney · Final".

**Fixed along the way**
- Stepping from a locked camo onto an owned one in the Armory left "Not earned yet" on screen.
- The online pages briefly read "Update the game." and ignored a press in the moment between the
  connection opening and the service's hello. They read "Waking the lists…" until it comes.

**For admins** (`tools/qsj_admin.sh`, the admin page)
- `queue grand open|close`: the Grand Tourney's switch. It starts closed.
- `lobbies`: every lobby, who is in it, who is ready, its server. The admin page's Queues tab too.
- `start A B --mode grand --grade fair`: a test Grand Tourney with the queues closed.
- A tourney's match record shows each person's placing, and "left" with the knight for a dropout.

**For developers**
- Service: `Grand/` (the lobbies over the queue's WebSocket, their rules, the code), a `grand` mode
  for the fleet (one server, entrants, the draw in the orders, a 3-hour lifetime, a 2-minute linger),
  and the `Grand` migration (`MatchPlayers.Placing`, nullable). `/v1/ranked/me` gains `grand`.
- Game: `Tourney.draw_grand`, `stand_in`, `from_wire`; `GrandHost` (the server), `GrandDirector` (the
  mirror at a fixed path in every arena); `GrandPage`, `GrandLobbyPage`, `GrandBracketPage`;
  `GrandRecord` on the stat sheet; `CrownArt` and `crown.tres` from `tools/gen_art.gd`.
- `tools/grand_check.sh` is the done-when (Compose); `tools/azure_check.sh` section 8 rides one on
  Container Instances; `tools/grand_shots.sh` takes 20 pictures; `tests/sim/grand_test.gd` holds the
  seeding over 1,000 draws a head count.
- `docs/azure/STUDY_GUIDE.md`: every concept this build touched, mapped to AZ-900, AZ-104, AZ-204
  and AZ-400, with talking points.
- Players on 0.26 must update: the service and its servers move to 0.27.0 with it.

## 0.26.1 - the Pavilion's Leave leaves (2026-11-20)

Found in the hand test of M26.

**Fixed**
- **Leave in the Pavilion only closed the page.** On a matchmade server you stayed seated and unready
  with nothing over the arena, riding a room where no pass forms: endless ammo, shots that never
  landed. The Pavilion came back when the room next changed, the 30 s ready cap readied everyone,
  and the match ran. Leave now asks "Leave the Pavilion?" and leaves, as B always did. Open Field
  rooms had the same button: a host's Leave now asks to close the room.

**For developers**
- `MenuPage.back_button_asks`: a page whose on-screen Back must go through `back()`, as B does. The
  Pavilion sets it.
- `tools/queue_check.sh` section 6 presses the real button, with the menus' attract joust running;
  `menu_kit_test` covers the button.
- Players on 0.26.0 must update: the service and its servers move to 0.26.1 with it.

## 0.26.0 - M26: Casual and Ranked Joust (2026-11-20)

CASUAL JOUST and RANKED JOUST are open. Queue from The Lists, accept within 15 s, and ride a stranger
on a server in Azure. Ranked rates you, Page to Champion. Settled in nine questions over three
rounds.

**New**
- **CASUAL JOUST:** first come, first served, first to 3. After the match, REMATCH (both must press
  it) rides again on the same server.
- **RANKED JOUST:** rated with OpenSkill, shown as the knights' tiers with divisions, "Knight II".
  Five placement matches first ("Unranked · 3/5"); you land a little low and climb. Champion shows
  its place: "Champion · 7th". First to 5. Win or loss only; the score doesn't count. No rematch.
- **The queue runs in the background**: browse the menus, or ride a Duel or practice. A strip says
  "Casual · 1:24 · CANCEL" (top right in the menus, bottom left over a match). The pause menu has
  LEAVE QUEUE.
- **Both queues at once**: the first match found takes you out of the other.
- **Match found**: ACCEPT within 15 s, over whatever you are doing. During a local match the pause
  menu opens first, and accepting leaves the match by its own way out (a tourney or Long Road run is
  kept). Declining takes you out of the queue, with no cooldown.
- **The Reckoning after a matchmade match**: REQUEUE, REMATCH (casual) and THE LISTS. Ranked adds how
  your rating moved: "Knight II ↑", "Promoted: Knight I", "Placement 4/5".
- **TOP 100** (with your place) and **HISTORY** (opponent, score, how the rating moved) on the queue
  pages.
- **Ping** to the servers on the queue page, with "High ping. Shots may land late." over 150 ms.
- **Discord** shows the queue and your own tier: "In the ranked queue · Knight II", "Ranked Joust ·
  Knight II · Rain, dusk". An opponent who is a person is never named.
- **Waking up**: the first visit of the day can take a minute or two ("Waking the lists…"); opening
  Multiplayer starts the service early.

**Changed**
- The Lists opens on CASUAL JOUST.
- Hosting or joining an Open Field room while queued asks "Leave the queue?" first.
- A banned account is told why when it signs in.

**Fixed along the way**
- A results page with a wide row of buttons could loop its layout until the game crashed (found by
  the new queue check).

**For admins** (`tools/qsj_admin.sh`, the admin page)
- `waiting`: who is in the queues, and every open accept prompt. A player's page shows their hidden
  rating.
- A ban takes a queued player out at once, with its reason, and off the top 100.
- **The queues start closed** on a new database: `queue casual open`, `queue ranked open`.

**For developers**
- The service: `Queue/` (the in-memory matchmaker, the WebSocket at `/v1/queue`), `Ratings/`
  (OpenSkill's Plackett-Luce, the ladder, the top 100 and history), `/v1/ranked/me`, `/v1/ranked/top`,
  `/v1/history`, `/v1/servers/{id}/rematch`. A migration, `Ranked`, adds the `Ratings` table and a
  rating before and after on each match player. 99 unit cases (openskill.py's vectors among them) and 14 integration tests.
- The game server: per-seat stand-in tiers in the orders (the leaver's ranked tier, Knight for the
  unranked), and casual's REMATCH as a signed note for the next match.
- `tools/queue_check.sh` is the done-when (five sections on Compose); `tools/queue_shots.sh` the
  pictures (21). `tools/openskill_ref.py` runs openskill.py 6.2.0 (`.tools/openskill-ref/`, from
  `tools/setup_cloud.sh`) as the ratings' reference. `tools/ws_probe.py` opens the queue's
  WebSocket for `tools/azure_check.sh` (`STEAM=1`).
- New flags: `--service=URL` (or `QSJ_SERVICE`; `off` for none). A harness or headless run has no
  service unless named, so no check wakes Azure.
- `docs/azure/OPERATIONS.md`: logs, alerts, scaling, secrets, backup and restore, cost, the queues
  and bans, deploying and rolling back, teardown.
- `MenuPage._fit` sizes a page's side margins from its own width.

## 0.25.0 - M25: the service and Azure (2026-11-19)

The game now has a service in the cloud: it checks a player's Steam sign-in, starts a game server on
Azure for a match, and keeps the result. Nothing in the menus uses it yet; Casual and Ranked Joust
open at M26. Settled in eleven questions over three rounds, and one more when Azure refused the
database in East US 2.

**New**
- **The service** (`service/`): C# on .NET 10, running on Azure Container Apps. It turns a Steam
  ticket into a player token, starts a game server per match on Azure Container Instances, hands out
  join tickets, takes the server's signed result, and keeps players, matches, bans and settings in
  Azure SQL's free database.
- **A game server says when it is ready.** It POSTs a signed note once it listens, and only then is
  its address handed out. Its report now keeps trying for about two minutes, long enough for a
  paused database to wake.
- **Admin, two ways:** `tools/qsj_admin.sh` and a page at `/admin/` on the service. Both sign in
  with Microsoft Entra ID and the Admin role. They cover game servers (and a test server), caps,
  bans, players and matches, the queue switches, and an audit of every change.
- **The whole flow runs on this machine** with Docker Compose (`tools/compose.sh`): SQL Server, the
  service, and game servers started as containers.
- **Azure, all as Terraform** (`deploy/terraform/`): a registry, managed identities everywhere (no
  passwords), Key Vault, logs, a $10-a-month budget with email alerts, Azure Policy denying other
  regions, expensive services and costly sizes, and a cost workbook.
- **On GitHub, private**, with CI (tests, both images, the gdUnit suite, `terraform plan`) and a
  Deploy workflow, both signing in to Azure with OpenID Connect: no stored secret.
- **Docs:** `docs/azure/BUILD.md` (step by step, from an empty subscription) and
  `docs/azure/ARCHITECTURE.md` (why each piece, the cost model, the security model).

**Changed from the plan**
- The database is in Central US; everything else is in East US 2, as planned. Azure would not make
  a SQL server in East US 2 for this subscription.
- dev's service runs inside prod's Container Apps environment, with its own database, vault and
  logs. This subscription may have only one environment.

**Fixed along the way**
- A fresh checkout could not export the dedicated server alone: the export listed folders that did
  not exist yet and failed (found by CI).
- The admin page showed every tab at once, and stretched a lone card and the sign-in button (found
  by looking at pictures of it).

**For developers**
- `tools/setup_cloud.sh` pins .NET 10.0.404, Terraform 1.17.2, Azure CLI 2.93.0 and GitHub CLI
  2.105.0 into `.tools/`; `tools/dotnet.sh`, `tools/tf.sh`, `tools/az.sh` and `tools/gh.sh` run them.
- Checks: `tools/compose_check.sh` (the flow on Compose), `tools/azure_check.sh` (on Azure),
  `tools/admin_shots.py` (pictures of the admin page). `cd service && ../tools/dotnet.sh test` runs
  45 unit and 10 integration tests (Testcontainers).
- Azure: `tools/azure_bootstrap.sh`, `tools/azure_deploy.sh`, `tools/azure_secrets.sh`,
  `tools/azure_destroy.sh`, `tools/azure_github.sh`. Releases: `tools/release.sh`.
- Orders gain `ready_url`. `tests/net/dedicated_check.gd` takes `--host=`.
  `tools/steam_live.gd` takes `--ticket-only --identity=`.

## 0.24.0 - M24: the dedicated server (2026-11-19)

The game can run as a dedicated server: headless, nobody in a chair, one match, run by orders the
service (M25) will give it. Players sit down on a signed join ticket. Nothing in the menus uses it
yet; Casual and Ranked Joust open at M26. Settled in eight questions over two rounds.

**New**
- **`--dedicated`**, and a **Linux Server export** that is nothing else (`tools/export.sh Server`):
  no window, no sound, no Steam, no Discord, no save file. Its frame rate is capped at the tick
  rate.
- **A container image** (`tools/server_image.sh`): the server export on a distroless base, glibc and
  nothing else.
- **Join tickets**: a JWT signed with a key made for each match. A forged, unsigned, expired or
  wrong-match ticket is turned away and never gets a chair. A ticket must be fresh to sit down;
  once it has seated its player, it brings them back for as long as the server lives.
- **A dropped player's rider rides on**, neutral, and can still be hit. They have 60 s to come back
  to the same chair. After that, ranked is a forfeit and a loss, and casual puts a knight in the
  chair. If the casual player comes back later, the knight makes way.
- **A client whose link drops dials its server again** every 2 s for 60 s ("Link lost. Riding back
  to the server..."), then gives up: "Server lost. Match void."
- **The match starts itself**: when everyone has pressed READY, or 30 s after everyone is seated.
- **Void**: nobody loses anything if a rider never arrives (90 s), the server dies, or the server
  reaches its lifetime cap (90 min). The local record keeps what was ridden, as a quit does.
- **The result is POSTed** to the service, signed with a second per-match key, and retried.
- **No host migration on a dedicated server**, and no succession order: it would hand strangers
  each other's addresses.
- **Signed in twice:** the new connection takes the chair, and the old one goes home with "Signed
  in elsewhere." instead of dialling back and taking it again.
- **The Pavilion on a dedicated server** shows your chair rather than offering others, and its
  chat offers the quick lines only: the server takes no free text from strangers.

**Fixed along the way** (found by looking at pictures of the new pages)
- A forfeit's results showed the winner with a full score nobody rode ("3 — 0"). They show the
  score as it stood, with "Ann forfeits." under it.
- The HUD said "WAITING FOR THE HOST" after a match on a dedicated server, which has no host.

**For developers**
- `tools/dedicated_shots.sh` photographs the new pages (12 pictures), with its own server and
  opponent.
- `tools/dedicated_check.sh` is the done-when (eight sections; `DOCKER=1` runs the image and
  measures its size and cold start). `tools/mint_ticket.py` and `tools/report_sink.py` stand in for
  the service. `tests/online/dedicated_test.gd` holds tickets, orders and the absent rider.
- New flags: `--dedicated`, `--orders=PATH`, `--ticket=JWT`, `--reconnect-window=SEC`.
- The server's orders come from `QSJ_ORDERS`, with the keys in `QSJ_TICKET_KEY` and
  `QSJ_REPORT_KEY` (`scripts/online/server_orders.gd`).

## 0.23.1 - a lone rider wins once (2026-11-19)

Found on the Deck, in the hand test of M23.

**Fixed**
- **A 1v1 room left with one rider looped for ever.** When the host died and the Deck took the
  match over, it was awarded the match, then another, then another, each in a new weather and
  hour, and nothing could stop it but closing the game. It happened to any room a rider was left
  alone in, an opponent leaving mid-match included. Now the one left is awarded the match once,
  and the room opens and waits, for somebody to join or for them to leave.
- **A room only takes a result from a match it started.** If anything ever ends a match while the
  room's doors are open, the room ignores it, so its pages can never be driven in a loop again.

**Why it happened**
- A side left empty for two seconds loses the match. A rematch schedules its first moment a few
  ticks ahead, and in those ticks the old match still read as "in play", so the empty side lost
  again. The room showed the result, rode a rematch, and round it went.

## 0.23.0 - M23: Open Field over Steam (2026-11-18)

Open Field can ride over Steam: invite a friend or share a code, and Steam's relay carries the
match, with no port forwarding. LAN and direct IP work as before. Settled in eight questions over
two rounds.

**New**
- **Host a Joust: Over STEAM / LAN & IP.** Steam by default where it runs, and remembered.
- **A Steam room shows its lobby code**, eight characters like `K7QM-2XA9`, to everyone in it.
  Anyone with the code can join; friends can also use Steam's Join Game.
- **INVITE A FRIEND**: your online Steam friends, one press each. **STEAM OVERLAY** too, where
  Steam's overlay is up.
- **Join a Joust: Lobby code** and **JOIN BY CODE**. A typo is caught before anything dials. Steam
  rooms on the LAN list join through Steam.
- **Invites during a match**: a toast, then JOIN on the pause menu. It asks before leaving, and
  leaves by the match's own way out, so a tourney or Long Road run is kept.
- **Steam names online**: "Ser ShadowXCC · The Unhorsed". A second player at the machine, and every
  offline mode, keep the profile's name.
- **Kick bars a Steam account**, so a restart no longer gets round it.
- **Host migration over Steam**: survivors dial the new host by SteamID, so it works behind NAT.
- **On a Deck**, text fields open Steam's keyboard, or the game's own if Steam won't.

**Fixed along the way**
- Over Steam, a returning player's token is held to their account, so nobody can claim another
  player's chair after a migration, or their place in the room.

**Without Steam** (not running, or GodotSteam not installed), Steam's controls are greyed with
"Steam is not running." and everything else works.

**For developers**
- GodotSteam 4.24 is fetched by `tools/setup_steam.sh` into the gitignored `addons/godotsteam/`.
  App ID 480 (Spacewar) for now: Steam shows players as "playing Spacewar".
- `tools/steam_check.sh` is the done-when. `tools/steam_live_check.sh` runs real Steam and the 480
  ticket proof, only when asked.
- **A Steam ticket for app 480 verifies** at Steam's Web API with an ordinary user key, so online
  identity is verified from the start rather than waiting on an own App ID.
- Harness scenes and headless runs never start Steam; windowed checks pass `--no-steam`.
- New flags: `--carrier=steam`, `--code=CODE`, `--no-steam`, `--steam`, `--fake-steam=N[:NAME]`,
  `--steam-log`.

## 0.22.2 - M23-M28 planned: online play (2026-11-18)

A design session, not a build. No code changed. What changed is the plan:
- In `docs/DESIGN.md`:
  - a new section, Online play;
  - three new locked decisions and three amended ones;
  - six milestone rows, with M10 folded into M23;
  - new folders in the project structure, eight new risks, and pointers from Transport, Progression and the tourney sketch.
- In `docs/UI_FLOW.md`: The Lists' tiles, Open Field over Steam, a new §4.13 for the online pages, and the Discord lines and planned checks.

Asked as 72 questions over 18 rounds.

**Why**
- CASUAL JOUST and RANKED JOUST have been locked since v0.16.1, waiting on Steam (M10, skipped) and a server-validated record.
- TODO.md asks for both, plus an online tourney, deployed on Azure with Terraform, and documented well enough to learn Azure from.

**The shape**
- Steam (App ID 480 for now) carries identity and Open Field: invites, lobby codes, no port forwarding.
- Matchmade play rides on dedicated game servers on Azure Container Instances, one per match, where nobody sits in a chair.
- A C# service on Azure Container Apps queues, matches, rates and records, with Azure SQL, Key Vault and a container registry.
- Terraform builds it, dev and prod. GitHub Actions deploys it on a version tag, after approval. The repo goes to GitHub, private.
- Budget alerts, Azure Policy and a cost workbook, under $10 a month once the credit is gone.

**The modes**
- **Casual Joust:** 1v1, first come first served.
- **Ranked Joust:** 1v1, OpenSkill ratings shown as the knights' tiers, 5 placements, no seasons.
- **GRAND TOURNEY:** 8 entrants, public or private lobbies, ready-up starts the draw, knights fill the gaps, one match at a time while everyone watches.
- **2v2 for all three at M28:** duos or solos, a separate ladder.
- A 15 s accept, a queue that runs while you browse, 60 s to reconnect, and a void if a server dies.

**The milestones**
- **M23:** Steam.
- **M24:** the dedicated server.
- **M25:** the service and Azure.
- **M26:** Casual and Ranked Joust.
- **M27:** the Grand Tourney.
- **M28:** 2v2.

Four Azure docs come with them, written to teach as they go: build, architecture, operations, and a study guide.

## 0.22.1 - models drawn right side out (2026-11-16)

The horse, the riders, the trees and most props were drawn inside out from
M12 on. You saw the inside of the far side of each model, and parts inside
it showed through: a rider's legs through the horse, the lance pole through
its body, trunks through their trees. Asked as four questions in one round.

**Fixed**
- Every model built from rings now faces out: the horse, the riders, the
  spectators, the trees, rocks, mountains, torches, the windmill, the
  pavilion, the tower and house roofs, the cups and the key.
- The horse's left eye shows. It faced into the head and was never drawn.
- The mane shows from the right. It was one-sided.
- Colours are unchanged. The models are lit on the side the sun is on now,
  so some may read lighter or darker than before.

**Why it lasted**
- M17 fixed the normals to match the face Godot draws, and proved it on a
  box. A box was the one shape already wound out. Every ring stack wound
  its faces toward its own axis, so the near wall was culled. A convex
  model keeps its outline either way, and every check measures where
  vertices are, not which side is drawn.

**Checks**
- `tools/forge_check.sh` has a section 7, "faces out"
  (`tools/facing_report.gd`). It fails any piece of any model whose faces
  point in: 0 of 239 now, 81 on 0.22.0. With the fix switched off on
  purpose it counts 81 too, so it can fail.
- `tools/forge_check.sh` passes: the models regenerate byte for byte, the
  fit is unchanged, a dressed mount draws 3,068 triangles (the mane adds
  10).
- Looked at, before and after: `forge_shots` (horse and rider),
  `ground_shots` (the arena), `world_shots` (a forest world, trees and
  mountains), `screenshot.sh` (the ride, the scope and the killcam),
  `menu_shots` (the Armory) and `tourney_shots` (the cups and the Shelf).
  No shot frames the crowd. The spectators face out by the check alone.
- `ground_check` passes, and so do 863 of 863 gdUnit4 cases.

## 0.22.0 - M22, the Long Road: the purse (2026-11-16)

The Long Road gets its purse: crowns, shops, gear, items, events, games of chance, perks on the
bosses, and roguelite kits and unlocks. The stops M21 left shut are open. Asked as 19 questions
in five rounds.

**Crowns**
- Earned by wins (more for a higher tier, a gate, the rival and the King's Champion), style kills
  and clean wins, the events and the den. On the couch each person has their own purse.
- About a piece of gear a town: some 300 crowns by the first town, gear 140-240, items 50-150, a
  life at the inn 120, a Pardon 300. Prices rise 8% a stretch.
- The Reckoning says what each joust paid.

**Gear, items, curses, trinkets**
- Ten pieces of gear, one of each for the run: Bigger chamber, Quick bolt, Steady hands, Hair
  trigger, Breastplate, Great helm, Destrier, Buckler and Range-finder (1v1), Scout's report.
- Five catches: Glass cannon, Courser, Blood money, Long glass, Heavy plate.
- Nine items in a pack, firing on their own: Mend, Farrier, Extra life, Field dressing, Second
  wind, Remount, Pardon. Bribe and Lucky charm are buttons where they apply. The pack holds any back.
- Remount: a fallen second is back on three seconds later, fresh, with a whole plate; the death
  still costs a life. The killcam replays it.
- The Buckler is a plate across the chest, up only while your scope is down.
- Four curses (Palsy, Rusted bolt, Marked, Lean purse) lifted at an inn or a shrine; ten trinkets
  from the Reliquary, three of them LEGENDARY.
- The Great helm, the Breastplate and the Buckler are drawn on whoever carries them.

**The road's stops**
- The smith, the stable, the inn and the tavern in every town; merchants on the road; a boss's
  spoils, one of three, after a gate or your rival.
- Nine events, each a card: a shrine, a toll bridge, a wager, an ambush (two to a horse; a perked
  pair in 2v2), a trick-shot range, a village tourney, a roadside find, your rival's challenge,
  and a knight who seeks to join a 1v1 run (or a second player takes that seat).
- Five games: Crown & Scope, Rota Fortunae (LOSE IT ALL takes the purse), Thimblerig (watch the
  cups; he cheats more for more), the Reliquary, Heads or Headshots (a fair coin for a life; never
  your last). The house keeps 4-7%.

**Bosses carry perks**
- Gate bosses and your rival one, the King's Champion two, from the gear and three of their own
  (Iron will, Twin chamber, Warhorse). The odd knight from stretch 4; more in the ride-on, where a
  1v1 run also meets two to a horse.

**Kits and unlocks**
- Kits: Marksman, Pilgrim, Pauper, Gambler, unlocked by towns, the capital and games won. The kit
  is yours, not the code's.
- The catches, the Great helm, Remount and the LEGENDARY relics unlock through towns, bosses and
  feats, and join the next road.
- Eight camos, a horse and a rifle a grade ridden to the capital; seven titles (Roadworn, Die'd,
  Long-Ridden, Gatecrasher, Wayfarer, Double or Nothing, Ride Till You Die'd); and the key to the
  capital on the Shelf, in the grade's metal, which also rises in the ceremony.

**Checks**
- New: `tools/purse_check.sh` (M22's done-when), `tools/purse_shots.sh` (37 pictures, looked at),
  `tests/net/purse_check.tscn` (the gear in the live sim), `tests/sim/gear_test.gd`,
  `tests/sim/purse_test.gd`. `tools/forge_shots.sh` takes `GEAR=` and `SOLO=`, and `KEY=1`.
- `tools/run_tests.sh` passes whole, the net sweeps included. M21's road check reads the joust and
  result log lines as they were; the purse's go on lines of their own ("[road] dressed …").
- A saved M21 run reads on. `progression.json` stays at version 5.
- The 30 road folk are locked, as the 128 knights were at M20.

## 0.21.0 - M21, the Long Road: the road (2026-11-16)

Ride Alone's THE LONG ROAD goes live: "Ride till you die'd". It is a long roguelike road of jousts
to the capital and the King's Champion, then a ride-on with no checkpoints. STORY takes its place
as the locked tile. The purse (crowns, gear, items, events and games) is M22; until then those
stops are on the map and shut. Asked as 21 questions in six rounds.

**The road**
- Seven stretches of six to eight stops, each ending at a gate's boss (best of 5) and a town. The
  seventh ends at the capital. A fork every two or three stops, now and then three ways.
- Jousts best of 3, road folk skirmishes best of 1, offers a tier harder for more renown. A gate
  and the capital cannot be ridden past.
- Four grades: Pilgrim's Way, Drover's Road (default), Knight's Road, King's Highway. The ramp
  blends; Champions come at stretch 6, 4, 3 or 2 by grade.
- Knights' styles phase in: Rushers first, all four from stretch 4. The 30 road folk ride plain.
- A rival: the first knight to beat you that you ride past comes back a stretch or two on, a
  tier up.
- About four hours a stop; Day 9 or so at the capital. Two stretches a season, from summer to a
  spring capital. Weather moves in fronts. The lands drift from one to the next.

**Lives and condition**
- Lives: 3 (cap 9) in 1v1, 5 (cap 12) in 2v2. Every death costs one.
- Wounds and a lame horse carry from round to round and joust to joust. A death freshens the
  fallen rider and their horse. An opponent's wounds end with their joust.
- Out of lives: back to the last town as you reached it, while fall-backs last (one to start).
  Out of lives before the first town ends the run.
- An inn mends you and sleeps you to dawn, free until M22.
- YIELD spends a life; SAVE & QUIT restarts the joust at 0-0 on RESUME. Saved after every stop.

**The world**
- The road is drawn beside the lists, moved out past the stands to x 45-51 m.
- Autumn: turned and bare broadleaf trees, stubble. Spring: fresh green and pale blossom. Snow
  lies all winter. All of it under the scenery's ceiling (worst 0.333 of 0.35).
- A gate's town and the capital are walled places in view of the lists, built from two new
  generated parts (a wall and a tower). The capital stands on a hill.
- The crowd: none in the wilds, a few at a village, a full stand at a gate and the capital, more
  as your renown grows.

**Weather, everywhere**
- Heavy rain and snow thicken the fog less by day: rain by 10% (was 25%), snow by 30% (was 50%).
  Nights are as they were. Two of the road's 88 worlds read just under the 70% floor at noon in
  the heaviest fall (67% and 69%); they read 77% and 81% now. Asked, and chosen over leaving it.

**Pages**
- Setup, the parchment map, a stop, a loss, a town, fallen, the capital and its ceremony, your
  road and the epitaph, the spoils. The ride between stops: 5 s down the road, any press skips.
- In a 2v2 the partner is a knight who climbs a tier a town, or the couch. At a town the couch
  pair can swap, hand the seat to the knight, or take it back.
- The herald calls each stop. The HUD shows lives. THE ROLL lists the road folk.
- A road record per grade; progression.json is version 5, with version 4 kept as .v4.

**Checks**
- New: `tools/road_check.sh` (M21's done-when), `tools/road_shots.sh` (33 pictures, looked at),
  `tools/road_report.tscn`, a road mode in the weather check, a road arm in `perf_check` and
  `deck_check`. `menu_check` walks the tile, the setup, the map and SAVE & QUIT.
- `knight_check` reads the save as version 5, and `field_check`'s THE ROLL counts the 128 and the
  road folk apart.
- `perf_check`'s road arm, at the capital: 0.84 ms a frame and 233 draw calls on this machine (the
  plain one-view arm: 0.64 ms, 186). The Deck number is still owed.
- Every `tests/net` check passes A/B against 0.20.2: 23 checks on each tree, the full latency
  sweep, the clamp and the proxy, with the shot counts within one hit of each other.

## 0.20.2 - five rounds a pass (2026-11-15)

The base supply goes from three rounds a pass to five, game-wide, as
TODO.md asks. The cap goes to seven, so the Long Road's chamber gear
(M22) has room. Asked as six questions in two rounds, and one asked
again once a measurement contradicted it.

**The supply**
- Fixed rule: 5 a pass, the new standard. Duel, the practice yards,
  Custom, rooms, the couch, the attract joust and the tourney all ride it.
- Drips: five marks, at 450 / 350 / 250 / 180 / 120 m. A full pass earns
  5, and each pass down the ladder one fewer: 5, 4, 3, 2, 1. It was 3,
  2, 2, 1, 1.
- A full chamber is five. Holding fire under the carrying drip banks to
  five and no more. Only gear will reach six and seven.
- The HUD shows a full chamber's pips: five, or the rounds a pass under
  the fixed rule.
- Rounds a pass goes up to 7 on Custom, in the room and in the tourney
  setup.

**Saved settings**
- On the first launch, a saved 3 a pass becomes 5: Custom, the last room
  and couch rules, the tourney's last setup. Pick 3 after that and it
  stays 3. A tourney in progress keeps its rules.
- Tourney codes from before still ride the same tourney.

**The bots**
- The Ambusher fires one round in the charge and holds four for your
  back, as it fired one of three before. Holding three was tried first.
  Its two charge shots killed riders before any turn came, and only 3 of
  17 shots were at a back.
- Plain bots no longer fire into their own aim clamp. Past 170 degrees
  off the heading the rifle cannot follow, so they now wait for the turn,
  as the Ambusher already did.

**Checks**
- `bot_check`, A/B against 0.20.1: the Squire fires 19 rounds, not 28,
  for the same 8 hits and 2 kills. 8 of the 9 it saves went at a target
  past its arc. The Knight, Champion and lethal arms are the same shot
  for shot. With five rounds the range lands 5 heads (was 3), the pair
  opposite a lone player fires 5 and hits 3 (was 3 and 2), and the 2v2
  over a bad link still has 0 disagreements.
- `bot_check` now fails on a bot round fired into the clamp at a target
  past it. On 0.20.1 the Squire's arm fails it, 8 times. Rounds where
  only a loose tier's wander touched the stop are reported, not failed.
- `bot_check`'s duel: the harness waited for 300 m and the Champion
  kills from 500 m. At 3 a pass the harness only scored when the
  Champion ran dry; at 5 it never fired (0:9). It now fires from 500 m,
  and both rifles land (9:4).
- `field_check`'s styles now sum two offsets of the harness's pattern,
  as its ladder does. The Ambusher is 5 of 9 at a back, as on 0.20.1,
  and the Marksman 27 of 37 past 400 m (0.20.1: 11 of 17). At one
  offset alone it was 5 of 12.
- `knight_check`'s spoils run picks a Rusher Champion. A random draw
  was an Ambusher a quarter of the time, and that timed out on 0.20.1
  too. It passes in full, 106 checks.
- New unit cases: the five marks, a full chamber, the sim's cap, saved
  3s moved once, and the 0.20.1 tourney codes reading the same. 797
  gdUnit4 cases in all.
- Looked at: five pips on the HUD, all lit at 500 m.
- `tools/run_tests.sh`: every section passes but two. The knight check
  drew an Ambusher Champion (fixed above, then re-run in full). The
  250 ms shot check fell under its 75% hit floor, 8 of 12, in the
  suite. Alone it passes 3 of 3 on both 0.20.1 and 0.20.2, interleaved
  (9-11 of 12 each), as it has since M15.

**Seen, not changed**
- An Ambusher Champion holds its rounds for a back and takes them at
  300-500 m, where it misses. Against a rider who neither moves nor
  shoots it killed once in four minutes, on 0.20.1 and 0.20.2 alike.

## 0.20.1 - M21-M22 planned: the long road (2026-11-15)

A design session, not a build. No code changed. What changed is the plan:
- In `docs/DESIGN.md`: a new section, two new locked decisions, two amended ones, two milestone rows, and a pointer from the endless seam.
- In `docs/UI_FLOW.md`: the Ride Alone tiles, the pause menu's YIELD and SAVE & QUIT, and a new §4.12 for the Long Road's pages.

Asked as 89 questions over 23 rounds.

**Why**
- Ride Alone's middle tile has been locked since M14, and the endless seam M17-M18 built for it has never been used.

**The road (M21)**
- The tile becomes THE LONG ROAD: "Ride till you die'd". Story Mode gets a locked tile of its own.
- A long road with forks, about seven stretches to the capital, each ending at a town that is a checkpoint, with a boss at its gate.
- At the capital, the King's Champion. Then you may ride on for score, with no more checkpoints.
- Some knights block the road and others offer a joust. Skirmishes are best of 1, most jousts best of 3, bosses best of 5.
- Every death costs a life: 3 to start (cap 9), or 5 in 2v2 (cap 12).
- Wounds and a lame horse carry over until mended. A death leaves you fresh.
- Out of lives, you fall back to the last town while fall-backs last. You start with one.
- Four grades, Pilgrim's Way to King's Highway, shift a blended ramp. Champions come in the back half, and styles phase in.
- The 128 knights, a rival who returns stronger, and a fixed cast of road folk.
- Each joust is a fresh spot beside the drawn road:
  - lands drift from one to the next;
  - days pass;
  - the year turns, with new autumn and spring palettes;
  - weather comes in fronts.
- Between stops, a short ride down the road, then a parchment map.
- A crowd by place that grows with renown, the run's score.
- Saved after every stop. YIELD costs a life, and SAVE & QUIT goes back to the menus.
- A bot partner rides at the road's tier, for that run only.
- A couch second shares lives, keeps their own purse and can swap seats at towns.

**The purse (M22)**
- Crowns, from wins, style, clean wins, wagers, events and games.
- Town smiths and stables, road merchants, and boss spoils.
- Ten pieces of gear: Bigger chamber, Quick bolt, Steady hands, Hair trigger, Breastplate, Great helm, Destrier, Buckler, Range-finder, Scout's report.
- One-use items that fire on their own: Mend, Farrier, Extra life, Field dressing, Second wind, Remount (the second climbs back on mid-round), Bribe, Lucky charm, Pardon.
- Some items have a catch, and some events curse you.
- Bosses, rivals and later knights carry perks too.
- Events: inn, shrine, toll bridge, wager, ambush, trick-shot range, village tourney, roadside find (sometimes a trap), the rival, and a knight who seeks to join. A joining knight turns a 1v1 run into 2v2, and a couch player may take their seat.
- Games of chance: Crown & Scope, Rota Fortunae, Thimblerig, The Reliquary, and Heads or Headshots, which stakes a life.
- Roguelite unlocks and starting kits, plus Long Road camos, titles and a trophy.

**First, v0.20.2**
- Five rounds a pass, game-wide, and a cap of seven, as TODO.md asks.

## 0.20.0 - M20: the tourney (2026-11-15)

Ride Alone's Tourney tile is open. Enter a single-elimination draw of 4
to 32 against the field and ride from the bottom to the cup, one venue
and one day, with a crowd watching.

**The tourney**
- Single elimination, 4 / 8 / 16 / 32 entrants. Best of 3, with a best
  of 5 final and a third-place match as options.
- Four grades: Village Fair, County Tourney, Royal Tourney, King's
  Joust. Each shifts which tiers ride.
- Starting from the bottom: the knights you would meet early are drawn
  from the foot of the grade, the later ones from the head. About one in
  six steps a tier outside it.
- The bots' own matches are rolled, not ridden. A tier apart, the
  favourite wins 70%; two apart, 85%. A style that beats another is
  worth 8 points. Upsets happen, and get a stamp.
- 2v2: a knight partner (by tier, rolled, or chosen by name), or the
  second player as your second.
- The couch: in 1v1 a second player enters on their own, drawn at
  random. Drawn together, it is a split duel. Otherwise one rides full
  screen and the other sits out, and earns nothing.
- One venue for the whole tourney, with a mashup name ("The County
  Tourney at N0scope Green"). A season: winter rolls clear or snow,
  summer clear, rain or storm.
- The day goes by: dawn first, the final at night under the torches.
  The new sky eases in over the same ground behind the bracket.
- A code for every tourney: "8HZV-XAGY-5ZRH". A friend's code rides the
  same draw, names, venue and weather.

**The pages**
- Setup in three tabs: The Field, Conditions, Rules. The last setup is
  remembered.
- The draw: names slam into the bracket, your first opponent last.
- The herald calls each match: "SEMI-FINAL — SER N0SC0PE".
- After a match, the Reckoning, then the bracket: a mirrored tree on
  parchment, your path in neon, scores in the winners' boxes, the fallen
  struck through. Focus anyone to scout them. A 32 opens on your quarter.
- The end: the final bracket, your road, the champion's ceremony in the
  arena (the camera circles the champion, the cup rises, the stands
  stand), and the spoils.
- Saved after every match. RESUME carries on; NEW DRAW gives the old one
  up (a yield) after a confirm.
- Paused in a tourney: YIELD (out, with a placing) or WITHDRAW (to the
  menus; the match starts again at 0-0).

**The record**
- Entered, won and best placing, by size and grade. `progression.json`
  is version 4; version 3 is kept as `.v3`.
- A trophy shelf: a fifth Armory tab, in 3D. Sixteen cups, wood to gold
  by grade, taller with size.
- Eight tourney camos, a horse and a rifle for winning each grade:
  Homespun, Hearthwood, Heraldic, Pewter, Damask, Silvered, Gilt,
  Crowned. Champion knights wear them.
- New titles: Participation Trophy, Fair Favourite, Giant Slayer, County
  Champion, Royal Champion, Bracket Buster, King's Champion. Tourney
  Tryhard now means 10 tourneys entered; whoever held it keeps it.
- **The roster is locked.** The 128 names stand. The 21 Champions took
  the tourney camos; every other knight is unchanged.

**The crowd**
- Stands of generated spectators beside the pavilions. They sit, stand,
  bounce and throw their arms up, and each side wears its lane's colour.
- Generated cheers, gasps, groans and a roar. A cheer for any kill, a
  gasp at a near miss, a groan for a broken plate, a roar and the
  airhorn when the underdog wins.
- None in a Duel or the Training Yard. A gallery online, on the couch
  and behind the menus. Fuller in a tourney, loudest in its final.

**Found**
- The first headless tourney crashed with "message queue out of
  memory". `MenuPage._fit` sizes the reading column from the scroll
  area, and the column's margins count toward that area's width; in a
  64 px headless window the two chased each other until the queue ran
  out. The tourney pages size theirs from the page. `MenuPage` itself is
  unchanged.
- Couch lineups: with the seats swapped for a match, the first build
  wrote a finish to whoever held the other seat. A tourney now addresses
  its people by profile, never by seat.
- From the pictures: names cut to "Sir H1", scores under the boxes, a
  tree taller than its page, a dark cup at night, the HUD's "R — RIDE
  AGAIN" over the ceremony, and a resumed bracket with its later rounds
  blank. All fixed.

**Checks**
- New: `tools/tourney_check.sh` (M20's done-when), with
  `tools/tourney_report.tscn` for the numbers and `--tourney-pilot`,
  `--tourney-autoride`, `--tourney-withdraw`, `--tourney-yield` and
  `--crowd` for the rides. The couch section rides a whole couch
  tourney with bots in the people's own chairs: an idle rider against a
  knight once lasted fifteen passes at 140 m unshot, so waiting for a
  kill made the check depend on luck.
- `tools/knight_check.sh` expects save version 4.
- The whole suite passes (`QUICK=1 tools/run_tests.sh`): every net check
  as at v0.19.0, the menu, knight, field and tourney checks.
- The exported Linux build rides a tourney of 4 to its end from a code,
  spoils and all.
- New: `tools/tourney_shots.sh`, 27 pictures of a real tourney.
- `tools/perf_check.sh` and `tools/deck_check.sh` gain a tourney final's
  crowd, in a storm at night. Here it costs 4 to 7 draw calls over the
  plain storm and no frame time: two views 1.19 ms mean, 2.52 ms p99,
  against 1.21 / 2.48 without the crowd. Every command-line arm now has
  the gallery's stands too, as the command line keeps the gallery. The
  Deck number is still owed.
- `tests/world/weather_check.gd --mode=hours` reads a rider at 500 m at
  the day's four new hours.
- `menu_check` expects no crowd in the Duel and the Yard.
- 788 unit cases, including the code, the draw, the ramp, the odds, a
  bracket ridden to its end, the save, the titles and camos, save
  version 4, and what the crowd reacts to and how loud it is.

## 0.19.0 - M19: the field (2026-11-15)

Every bot that shoots back is now one of 128 named knights. Each has a
tier, a riding style, a device on its banner and a camo, and every
install has the same 128.

**The knights**
- 128 of them, generated from numbers in the repo by
  `tools/gen_roster.gd` into `resources/knights/roster.json`, byte for
  byte the same every run.
- Names are a mashup: half leet medieval ("Sir Lancel0t"), half gamer
  words ("Ser N0sc0pe"), some wrapped as xX_Name_Xx. Sir, Dame or Ser.
- The epithet hints at the style and the tier: a Page Rusher is "the
  Hasty", a Champion Rusher "the Relentless".
- A device on every knight's banner: a field division, a charge (cross,
  star, crescent, crosshair, hitmarker, skull, crown and more) in a darker
  or greyer tone of the lane colour. No two alike. People's banners stay
  plain.
- Any camo, earned or not.
- **The word tables are drafts for review** (`lines.json`, "knights").
  The roster stays provisional until M20, then never changes.

**Six tiers, four styles**
- Page, Squire, Hedge Knight, Knight, Banneret, Champion. Squire, Knight
  and Champion keep their numbers. Hedge Knight and Banneret are derived
  from their neighbours.
- The Page shoots only on the three closest passes, loosely, and never at
  the head. It wounds; it rarely kills.
- Rusher sprints and shoots close. Marksman brakes and shoots from 400 m
  and out. Ambusher keeps two rounds for your back once you have crossed.
  Weaver swings across the whole lane, scope up or not.
- A style never changes aim. A test pins every accuracy column to the
  tier's.
- 21 or 22 knights a tier, at least five of every tier and style.

**Where you meet them**
- Duel and Sparring: pick a style and a tier, and a reveal card shows
  the knight you drew. RIDE, or back out: no redraw. Knights you have
  not met are drawn three times as often.
- CHOOSE KNIGHT picks a knight you have already met, by name.
- Custom draws a knight for each empty chair, with a "Knights ride" row.
- Lobby and couch rooms: each chair steps through "Any Page" to "Any
  Champion", CHOOSE KNIGHT seats one you have met, and FILL THE CHAIRS
  draws knights with their styles rolled.
- The herald names the knight on round 1: "SER N0SC0PE THE BOLD —
  KNIGHT, RUSHER".
- The Reckoning names it, with "Knight · Rusher" under the name.
- Discord: "Duel 1v1 vs Ser N0sc0pe · Storm, night".
- The menus' joust: two knights from Knight up, named in a caption.
- `--bot=knight` on the command line is still a plain bot. Use
  `--bot=k042` for a knight, or `--style=random`.

**The record**
- Each profile keeps met, beaten, knocked out by and rode with against
  every knight. `progression.json` is version 3; the version 2 file is
  kept as `.v2`.
- THE ROLL, a fourth Armory tab, lists all 128. A knight you have not
  met is "???" and a shadow until you ride with or against it.

**Changed from the plan**
- In 2v2 each knight rides its own style (decided at Start M19).
- The Ambusher shoots at a back whenever it can reach one after the
  horses cross, not only in the turnaround: turnaround shots from the far
  line were 300-500 m and all missed.
- The Weaver weaves wide, not fast. A horse crosses the lane at 4 m/s at
  most, so a fast weave came out narrower than a plain knight's.

**Found**
- The bot check's target strafes in a square wave, and bots aim where a
  rider is, not where it will be. The first Banneret fired 56 rounds,
  every one in the snap window, and missed every head by about 6 cm. Its
  reaction time put each shot on a full-speed strafe. The ladder is now
  measured against a rider that keeps its line (`--straight`).
- A rider's aim stops 170° off the heading, so after the cross a target
  more than about 25 m behind cannot be aimed at. Bots fire anyway, into
  the clamp. The Ambusher now waits for the arc. The plain bots still do
  it, because fixing it moves bot_check's numbers. Left for later.
- The first export left `roster.json` out of the game's pack (the presets
  took only `resources/ui/*.json`), so a shipped build would have had no
  knights. Both presets now include `resources/knights/*.json`, and the
  exported Linux build seats `--bot=k042` as Ser N00b.
- Two bugs no check could see, found in `tools/menu_shots.sh`'s pictures:
  THE ROLL's rows were too short, so each second line ran under the next
  row. An unmet knight's shadow kept its shield plate bright red.
- Squire, Knight and Champion on bot_check's own arm read 0.071 / 0.333 /
  0.692 kills a shot, the numbers it has recorded since v0.12.1: the
  plain bots did not move.

**Checks**
- New: `tools/field_check.sh` (M19's done-when). The roster regenerates
  byte for byte. Six tiers never fall down the order. Each style rides
  like itself in a real match. Three processes agree on the knights, and
  the host's successor keeps them. A pad walk: a v2 save, a Duel by tier
  and style, no redraw, CHOOSE KNIGHT, THE ROLL. The boldest device still
  reads at 500 m.
- `tests/net/bot_check.gd` takes a knight id and reports how a bot rides
  (`--straight`, `--pattern-offset`). `tests/net/migration_check.gd` can
  seat knights (`--knights`).
- The menu and knight checks walk the reveal card. The knight check's
  spoils run checks the Reckoning names the knight and the save met it.
- `tools/run_tests.sh` runs the field check. The whole suite passes.
- 761 unit cases, including the roster, the styles and save version 3.

## 0.18.5 - M19-M20 planned: the field and the tourney (2026-11-15)

A design session, not a build. No code changed. What changed is the plan:
a new section, three locked decisions, three amended ones and two
milestone rows in `docs/DESIGN.md`, and the matching pages in
`docs/UI_FLOW.md`, with a new §4.11 for the Tourney. Asked as 57
questions over fifteen rounds.

**Why**
- Ride Alone's Tourney tile has been locked since M14.
- A tourney needs opponents worth climbing past. Today a bot is a tier
  label, "Knight (bot)", with the starter camo and a plain banner.

**The field (M19)**
- Six tiers: Page, Squire, Hedge Knight, Knight, Banneret, Champion.
  Squire, Knight and Champion are unchanged.
- Four riding styles: Rusher, Marksman, Ambusher, Weaver. A style changes
  how a bot rides and when it shoots, never its aim. In 2v2 it is the
  team's.
- 128 built-in knights, the same on every install and fixed for ever.
  Each has a mashup name, a heraldic device on its banner and a camo.
- Knights ride wherever a bot does: Duel, Training Yard, lobby and couch
  chairs, and the menus' joust.
- Pick by tier and style, or choose a knight by name.
- Each profile keeps a record against each knight. THE ROLL, a new
  Armory tab, lists them all.
- Discord may name a knight. It still never names a person.

**The tourney (M20)**
- Single elimination, 4 to 32 entrants, best of 3. The final can be best
  of 5, and there is an optional match for third.
- Opponents ramp from weak to strong, with some mixing. A grade shifts
  the whole ramp, from Village Fair to King's Joust.
- The bots' own matches are rolled, and upsets happen. A loss puts you
  out.
- In 2v2 you ride primary. Your partner is a knight or a couch player.
  Two couch players can also enter separately.
- One venue for the whole tourney, with a generated name. A season,
  weather per match, and a day that passes from dawn to night.
- The draw is revealed before match one, and the herald calls each match.
- An animated bracket comes between matches: upsets stamped, and any
  entrant can be scouted. At the end: the final bracket, your road, a
  ceremony and the spoils.
- Saved after every match. Pausing offers YIELD or WITHDRAW. A tourney
  code replays the same draw.
- New rewards: a tourney record, titles, camos and a trophy shelf.
- A crowd you can see and hear: in tourneys, online, on the couch and
  behind the menus. None in Duel or practice.

**Multiplayer, later**
- One match at a time while everyone watches. Knocked-out players can
  watch on or leave.
- Matchmaking waits about a minute for people, then fills with bots.
- Casual and Ranked queues, built with Casual and Ranked Joust.

## 0.18.4 - Discord on older Linux (2026-11-14)

**The fix**
- Discord status now works on Ubuntu 22.04, Debian 12 and SteamOS 3.4.
  Before, the Linux extension failed to load there and status quietly
  stayed off. The game itself always ran.
- The Linux extension is built with Godot's own Linux SDK (GCC 13.2 for
  glibc 2.28), not this machine's g++. It asks for glibc 2.25, down from
  2.38. Godot asks for 2.28.
- The 2.38 came from the C++ runtime linked into the extension, not from
  this game's code, so older headers alone could not have fixed it.
- `tools/setup_native.sh` fetches the SDK (123 MB) into `.tools/linux-sdk/`.
  Linux builds no longer fall back to the machine's g++.
- Windows is unchanged.

**Found**
- Discord's own library needs glibc 2.29. On a 2.28 system the game runs
  and the extension loads, but status stays off. Nothing we build changes
  that.
- The extension now carries RPATH, not RUNPATH (the SDK's linker). Both say
  `$ORIGIN`, and Discord's library is found the same way.

**Checks**
- `tools/discord_check.sh` gains two sections. Each Linux build must ask for
  no newer glibc than Godot's 2.28. Then Godot is started by the SDK's own
  glibc 2.28 loader, against the SDK's libraries alone, and must load the
  extension, and that loader must resolve every Linux build, the shipped one
  included. On 0.18.3's build both fail, the second with Godot's own
  "GLIBC_2.38 not found", the bug as players met it.
- New: `tools/glibc_floor.sh`, the newest glibc a library asks for.
- `tools/export.sh` refuses to ship a Linux extension that needs more than
  2.28.
- Looked at, on this machine: a windowed run still gets "Discord status:
  shown" from Vesktop, and the exported library resolves under the SDK's
  glibc 2.28.
- `tools/run_tests.sh` passes in every section: 211 scripts, 733 gdUnit4
  cases, the net checks and the shot sweep.

**Seen, not changed**
- A windowed `--quit-after` run on the menu prints "4 resources still in
  use at exit", with or without Discord.

## 0.18.3 - your own plate leaves the scope (2026-11-14)

**The fix**
- 2v2: a primary's scope went solid maroon whenever its second screened
  the primary's head. The plate is held high to do that, 0.9 m in front
  of the primary's raised sight, and it filled the glass.
- It was live, not only in the killcam. A bot second screens the head
  by default inside 240 m (a champion inside 420 m), so a primary with a
  bot second was blind across its whole killing range. The replay was
  just showing what the scope had shown.
- A scoped camera now leaves out its own team's plate, as it already
  left out its own torso and banner. Everyone else still sees it, and so
  does the primary riding in third person.
- Drawing only. Your own plate never stopped your own rounds, so no shot
  changes.

**Why it hid so long**
- The only live scope frame on file was at 450 m, before any second
  screens. The killcam frame was at 176 m. They looked like a live view
  and a replay of the same thing, and they were not.

**Checks**
- New: `tests/client/own_plate_test.gd`. The plate is on its horse's
  layer, a scoped primary leaves it out but still draws its second, and
  the new bits clash with nothing. It fails on 0.18.2.
- `tools/screenshot.sh` gains `scoped-fire-<gap>m`: the live scope a tick
  before each shot, with the second's plate job in the log.
- Looked at, 2v2 at 176 m with the plate at 60 degrees: maroon live and in
  the killcam on 0.18.2, and the enemy pair in the glass on 0.18.3.
  Splitscreen, the fall replay and 1v1 are unchanged, and both halves still
  draw the plate while riding.
- `tools/run_tests.sh` passes in every section: 211 scripts, 733 gdUnit4
  cases, the net checks and the shot sweep.

**Seen, not changed**
- In 2v2 the first kill plays a killcam while the round goes on, so the
  live riders are hidden for 2.8 s mid-charge.

## 0.18.2 - the corpse falls (2026-11-14)

**The fix**
- 2v2: when the primary died, the second reseated into the saddle the
  body was still slumped in, and the two overlapped. The body now leaves
  the saddle before the survivor arrives.
- Every dead rider falls: 1v1 and 2v2, primary and second. It slumps,
  topples off one side, and lies face down where it landed until the
  round ends. The horse rides on.
- The side is random, and every peer sees the same one. It falls the
  other way if it would land on the tilt or the outer rail.
- It is out of the saddle by 80% of the reseat delay (400 of 500 ms),
  so the timing follows if that netcode number changes.
- Drawing only. A dead rider has no hitboxes, so nothing about a shot
  changes, and nothing in the simulation was touched.
- The survivor sits up once reseated. The hunched front-seat body had
  its legs tucked for the wrong saddle.

**Killcam**
- Replays now show the victim slump and fall. Until now a ghost never
  died: it rode on upright through the replay.
- Replays read their own clock for who holds the rifle, the reseat and
  the fall. Before, a ghost read the live clock.
- A body that fell before the replay opens is not drawn, since where it
  landed is out of shot.

**Checks**
- New: `tests/client/rider_fall_test.gd` (the fall's numbers) and
  `tests/client/rider_view_fall_test.gd`, which loads the real figure
  without a window and counts where its vertices land. The first build
  passed the numbers and drew a pair of boots: the torso had landed
  pointing into the ground. Now only the arms, which reach forward for
  the rifle, are under the chest (12.5% of the figure), and nothing
  stands taller than 0.49 m.
- `replay_buffer_test`: a ghost reseats its second at the replayed tick.
- `tools/screenshot.sh` gains `FALL=1` (the fall side-on, killcam held
  off), `FALL=replay` (the same death in the killcam) and `FALL=second`
  (then a kill by the reseated survivor, replayed).
- Looked at: a 2v2 primary slumping over its second, toppling off, and
  lying face down while the survivor rides on upright with the rifle; a
  1v1 death the same; the killcam showing the fall through the scope.
- `tools/run_tests.sh` passes in every section: 210 scripts, 727 gdUnit4
  cases, the net checks and the shot sweep, 600 ms included.

**The maroon killcam (TODO.md)**
- Fixed in 0.18.3. It was the second's plate, and live play had it too.

## 0.18.1 - Deck numbers, measured (2026-11-14)

The Deck number, owed since M4, is in. On an LCD Steam Deck in Game Mode
(SteamOS 3.9.5), every case holds 60 fps at 1280x800, with room to spare.

**The numbers** (medians of three passes, in the heaviest world)
- GPU per frame: 1v1 1.9 ms, splitscreen 2.3, a storm at night in
  splitscreen 3.0, the menu 4.0. The budget is 16.7.
- Unpaced, the slowest case averages 6.1 ms, with a 99th percentile of 10.0.
  The CPU sets that pace, not the GPU.
- As shipped, capped at 60: no dropped frames, and no frame over 50 ms in
  any of the 60 runs.
- Power at 60 fps: 4.0-4.8 W for the APU, an estimated 4.6-5.0 hours of
  battery.
- Low saves 0.6 ms of GPU. Medium saves nothing on a Deck. Torch shadows off
  saves 0.12 ms; Reduced weather 0.02 ms.
- No Deck-specific defaults are needed. Proposals are in docs/DESIGN.md.

**The profiler**
- Fixed: since M14, every match it measured ran with vsync on, because the
  arena re-applied the settings. Frame times read the monitor, not the frame.
- The warmup now starts when the world is up, not at boot.
- Frame times come from the wall clock, and new lines report the pacing,
  the preset, the world, load time, dropped frames and hitches.
- Where no vsync-off mode is offered, it asks for mailbox.

**New flags**, for the run only and never saved
- `--quality=low|medium|high`. Low also picks Reduced weather and no torch
  shadows, as choosing it in the Tinkerer does.
- `--weather-fx=full|reduced|off` and `--torch-shadows=on|off`.
- `--profile-shipped`: measure with vsync and the frame cap as set.

**Tools**
- `tools/deck_check.sh` runs the measurement on a Deck over SSH. It exports,
  copies the build across, adds it to the Deck's library once, and has Steam
  launch every arm in Game Mode. It reads the Deck's power, clocks and
  temperatures alongside, and puts the Deck back as it found it.
  `RECORD=1` keeps the rows in `docs/perf/deck.tsv`.
- `perf_check` now rides Forest on Hills, the heaviest world, so its numbers
  are a floor and match the Deck's.

**Found**
- A world takes 77 ms to put up on a Deck, twice the desktop budget. It
  happens behind the fade, so no one sees it.
- The Linux Discord extension needs glibc 2.38, so older distros run with
  Discord status off. Noted in TODO.md.
- This Deck's battery fuel gauge reports nothing, so the battery estimate
  uses the rated 40 Wh.

## 0.18.0 - M18: time and weather (2026-11-14)

Every match now has an hour and a weather, rolled with the world: dawn,
noon, dusk or night, in clear skies, rain, a storm or snow. It changes how
the world looks and sounds, never a shot.

**The hour**
- Dawn and dusk put a low sun across the lane, so nobody rides into it and
  long shadows fall over the lists. The skies glow gold and red.
- Night is bright and moonlit: stars, silver-blue moonlight, and the
  banners and pennants glow in their lane colours.
- Torches stand every 50 m down both rails. They burn at dawn, dusk, night
  and in storms, flicker, throw embers, and the nearest throw shadows.

**The weather**
- Rain and snow fall around you, light, steady or heavy, rolled per match.
  The air thickens a little, never enough to hide a rider.
- Rain darkens the ground and leaves puddles. Rounds splash into it.
- Snow turns the land, the trees, the roofs and the mountains white, lies
  on top of the lists and the rails, and leaves the lane a trodden track.
  Rounds puff powder.
- Storms bring lightning about once a pass: flashes that light the field,
  bolts over the horizon, and now and then a strike on a tree or tower
  near the field. A struck tree burns, then smoulders. Thunder arrives
  late, from where the bolt landed. Every player and every killcam sees
  the same bolt.
- Drops and flakes land on the scope glass, never on the reticle.
- Trees, pennants and banners sway in the wind, harder in a storm.
- Horses' breath steams in the cold, and their hooves throw spray in the
  rain and powder in the snow.

**The sound**
- New beds: rain, a storm, birdsong by day, crickets and an owl at night,
  the torches' crackle, and a snow hush in place of the wind.
- Thunder claps close by and rolls far off.

**Choosing it**
- Weather and Time are rules now, beside Landscape and Terrain: Random by
  default, pinnable on Custom and in the lobby room. The odds: Clear 40,
  Rain 25, Snow 20, Storm 15; Noon 40, Dawn, Dusk and Night 20 each.
- The pause menu and the results page name the conditions:
  "Valley · Hills · Storm · Night". Discord ends the mode line with them:
  "Practice 1v1 · Knight bots · Storm, night".

**Settings**
- Display › Weather effects: Full, Reduced or Off (the rain and snow, the
  drops on the scope, the sway). Choosing the Low preset picks Reduced.
- Display › Torch shadows: on or off. Choosing Low turns it off.
- Reduced flashing now also softens lightning to a slow glow, without the
  bolt.

**For the endless mode, built and tested but not used by matches**
- The hour runs on a continuous clock, and the weather and hour can ease
  into new ones over any number of seconds (a storm rolling in).

**Verified**
- `tools/weather_check.sh`, M18's done-when. Every hour, weather and
  intensity builds (48). Two real processes see the same storm, bolt for
  bolt. Five matches' sound logs carry the right beds. In all 16
  combinations at the heaviest fall, the far rider at the 500 m opening
  pass keeps at least 70% of the contrast it has at a clear noon: worst
  74% (a dawn storm, through the scope) and 82% (noon rain, at the hip).
  At night the glowing banner reads 1.7 to 5.7 times better than at noon.
  A storm at night ridden to a kill: 402 killcam frames, every one showing
  the flash its tick had, and no thunder repeated.
- `tools/weather_shots.sh` shot all 16 from seven views, and the pictures
  were looked at. They found four things no check could: white clouds on a
  black night, puddles like sheets of paper, flames burning white, and
  torch views that framed no torch.
- `tools/world_check.sh` still passes: no edge in 876 frames. A world now
  takes up to 194 ms to compute off the frame (budget 400) and 16 ms to put
  up (budget 40).
- `perf_check` gains storm-at-night arms and rides the rest in a clear noon.
  On an RTX 3080 a storm at night costs 0.10 ms of GPU at one view and
  0.18 ms at two. The Deck number is still owed.

## 0.17.0 - M17: the wider world (2026-11-14)

The lists no longer float in a grey void. Every match is ridden in a world
rolled around them: land to the horizon, mountains, a castle on a hill, and a
real sky.

**The world**
- Four landscapes: Valley (pines and peaks all round), Countryside (farmland,
  hedgerows, a range or two of mountains), Moor (open, rocky, low far hills)
  and Forest (a treeline walls the field).
- Three terrains: Hills, Bowl and Plain. Hill height is rolled per match, from
  gentle to big.
- One hero landmark in view of the lists, usually a castle on a hill, and two
  to four more far off in the haze: villages, farms, windmills, watchtowers,
  forests.
- Faceted mountains several km out, under their own haze.
- A generated sky: a gradient, the sun, drifting clouds. Moon and stars are
  in it for M18's nights.
- A new world every match: Ride Again, a lobby rematch and every attract
  rematch roll again. It changes behind a short fade and never during a
  killcam.
- No edge is ever on screen, from any rider pose, the scope or the menu
  cameras.

**Choosing it**
- Landscape and Terrain are rules, Random by default, on Custom and in the
  lobby room. The host can pin either one. Weather and Time get their rows in
  M18.
- The Training Yard and Custom ride in Clear at Noon (it matters from M18).
- The room's summary names what is pinned: "... · Valley · Hills".

**The field**
- The flat ground now reaches 100 m past each rail and each end of the lane,
  and it is solid: a stray shot anywhere near kicks up dust. It is the same
  size in every world, so the world can never change a shot.

**Settings**
- The Low quality preset thins the world: half the far trees and the far
  landmarks' small buildings.

**For the endless mode, built and tested but not drawn in matches**
- A road through the ends of the lists, out to both horizons.
- Landscapes are numbers that blend into each other.
- A world's time is an hour from 0 to 24 rather than four names. M18 lights
  it, and adds smooth changes of weather and hour.

**Fixed along the way**
- Every generated model was lit inside out, since M12. The sun lit the
  shaded side of the horse, the rider and every prop. All of them now face
  the light.
- `tools/screenshot.sh` put a status on the developer's Discord profile. It
  passes `--no-discord` now.

**Verified**
- `tools/world_check.sh`, M17's done-when. 73 camera poses in each of the 12
  worlds (every rider view, the scope, the four attract shots, which the
  lobby's spectator shares, and the menu's still) render against a magenta
  sky: 876 frames, 0 pixels of sky below the horizon. Broken on purpose (no
  rim, land stopping at 2 km), it counts 7,629, so it can fail.
- The same seed plans the same world twice; two real processes print the same
  placement hash for a pinned Moor Bowl. A world computes in at most 129 ms
  off the frame and goes up in at most 16 ms, behind the fade (budgets 400 and
  40). Low draws less in every world.
- `tools/run_tests.sh` passes in every section on 0.17.0, as it does on 0.16.3
  in a worktree: 196 scripts, 673 gdUnit4 cases (32 new), every multi-process
  check at every latency with the bigger solid field.
- `tools/world_shots.sh` shot the 12 worlds from eight views, and they were
  looked at. That found the land drawn too bright, the Valley's hills rising
  like a wall, hero landmarks too small to read and blocky clouds in the
  scope. All fixed.
- `tools/menu_shots.sh` (47 pages) and `tools/screenshot.sh` were looked at too.
  Both builds export; the Linux one rolls and plans a world headless and puts
  one up in a window.
- `tools/perf_check.sh` on this desktop: the world adds 0.05 ms of GPU at one
  view and 0.14 ms at two, and draw calls go from 66 to 177 (one view) and 113
  to 335 (two). The Deck number is still owed.

## 0.16.3 - M17-M18 planned: the wider world (2026-11-14)

A design session, not a build. No code changed. What changed is the plan:
a new section, a locked decision and two milestone rows in
`docs/DESIGN.md`, and the matching pages in `docs/UI_FLOW.md`.

**Why**
- The lists sit on a 64 m x 740 m strip of turf in flat grey fog. Riders
  and the menu cameras can see where the ground stops.

**The world (M17)**
- A world is rolled around the lists each match. There are four
  landscapes (Valley, Countryside, Moor, Forest) and three terrains (Hills,
  Bowl, Plain). Landmarks suit the landscape: a castle, a village, forest
  belts, windmills and watchtowers.
- Faceted mountains from the Forge stand several km out, and a generated
  sky has a sun, a moon, stars and clouds.
- The flat field becomes solid to stray shots. It is one size in every
  world, so the simulation never depends on the roll.
- Done when no camera can see an edge, measured from every rider pose,
  the scope and the menu cameras.

**Time and weather (M18)**
- Dawn, Noon, Dusk and Night; Clear, Rain, Storm and Snow. Fixed for the
  match, and look and sound only.
- The low sun sits across the lane, so nobody rides into it.
- Night is moonlit, with glowing banners and torches that throw
  flickering shadows.
- Snow is a full winter scene.
- Storms bring flashes, bolts, delayed thunder and the odd strike near
  the field. Every peer and every killcam sees the same bolt.
- Scope drops, wind sway, wet ground and weather-aware impacts. New
  rain, storm, night, birdsong and snow ambience.
- Done when a rider reads at 500 m in all 16 combinations, measured.

**Choosing it**
- Random by default. The host can pin Landscape, Terrain, Weather and
  Time in the lobby room and on Custom rules.
- Weather odds favour fair days. The Training Yard rides in Clear at Noon.
- The conditions are shown in the room, on Discord, and on the pause menu
  and results page.
- New settings: Weather effects and Torch shadows. The existing reduced
  flashing toggle will tame lightning too.

**Ready for the endless mode**
- A road past the lists, a continuous clock, smooth weather and time
  blends, and blendable landscapes. Built and tested, but no match uses
  them.

## 0.16.2 - no knight on an empty seat (2026-11-13)

**The fix**
- A 1v1 horse carries one knight. Since the art pass, every 1v1 also drew
  a hunched second on the front seat: no plate, no hitboxes, so shots went
  through it. The empty chair hid the old capsule but not the model.
- Everywhere a horse is drawn: Duel, the Training Yard, couch and online
  1v1, a 2v2 short a player, the joust behind the menus, and killcams.
- Killcam replays now re-read who is in which chair at every replay, not
  just the session's first. The lobby room changes chairs between matches,
  and a replay would otherwise have hidden a rider who sat down later.
- A 1v1 horse draws one knight fewer, so it costs fewer triangles.

**Checks**
- `tools/pageant_check.sh` gains an empty-chair line: it empties the
  front seat and fails if anything there is still drawn. Without the fix
  it failed (the knight's body and helm); with it, 0. Every other fit line
  is unchanged.
- `tools/run_tests.sh` passes in every section: 190 scripts, 653 gdUnit4
  cases, and the shot sweep, 250 ms included.
- Looked at: a horse side-on with the front seat empty (one knight) and
  filled (the hunched second, its plate, the raised rifle).

## 0.16.1 - the mouse lights the menus, and no Godot splash (2026-11-13)

A polish batch: hover feedback, a cleaner launch, and a locked Casual Joust.

**The mouse moves the focus**
- Pointing at a button, tile, row, slider or field focuses it, with the
  same tick and hitmarker as a d-pad step. One highlight, the neon focus.
- Everywhere: the main menu, every page, the lobby room, the results and
  the pause menu. One hook in `MenuStack`, which all of them sit on.
- Only a real mouse move does it. A row rebuilt under a resting cursor
  never takes a pad player's focus. Nor does a held button (a slider
  drag), a captured mouse (aiming), a field being typed in, or The Reins
  waiting for a key.

**A cleaner launch**
- No Godot boot splash: the window stays the house near-black until the
  first frame.
- The intro's emblem and wordmark leave first; the backdrop lifts after.
  The logo no longer hangs over the main menu.

**The Lists**
- New, locked: **CASUAL JOUST**, "Online casual · matchmaking", the casual
  form of Ranked. Three jokes drafted in `lines.json` for review.
- Order: Casual, Ranked, Open Field, Same Couch. The page opens on Open
  Field, the first tile that goes anywhere.
- RANKED JOUST reads "Online comp · matchmaking". OPEN FIELD reads
  "Online · host or join", and its breadcrumb is now **Private**
  ("Multiplayer › Private › Host").

**Checks**
- `tools/run_tests.sh`: 190 scripts, 653 gdUnit4 cases (12 new: hover,
  The Lists' order and focus, the intro's exit, the splash off). Every
  other section passes, the menu, room and knight walks among them.
- One miss: the 250 ms shot check fell under its hit floor (8 of 12) inside
  the suite, as it did on v0.14.0 and at M15. Alone it passed 3 of 3
  (11/12, 10/11, 9/12). Its harness is a bare node with no menus in it.
- The held-button, typed-field and Reins guards were each broken on
  purpose, one at a time, and each failed its own test. The real-move
  guard is a backstop: a still motion never reached the hover without
  it either. The captured-mouse guard has no headless test.
- `tools/menu_shots.sh`: 47 pictures, looked at. New: the intro on its
  way out (no logo), the main menu and The Lists under the mouse.

## 0.16.0 - M16: the Armory rework and rebinding (2026-11-13)

The Armory becomes a knight's own page, camos are earned now, and every
riding and match control can be remapped.

**The Armory**
- One big rider on the horse, rifle and plate, turning on a stand, in place
  of the two small previews. Focus the Rifle picker and the camera closes in
  on the rifle in the rider's hands.
- Three tabs: Paint, Knight, Record, with a Profile picker on each.
- Up to 8 profiles. NEW KNIGHT, STRIKE OUT (asks first, never the last one)
  and RIDE AS THIS (makes it seat 1's) are on the Knight tab.
- Squire Up, and the "On this machine" roster on Host and Join, have a
  profile picker per seat, remembered per seat. Two seats never share one.

**Unlocks are on**
- All six earnable camos count matches against people, at the thresholds
  written at M8: Woodland 25 headshots, Ash 50 rounds won, Oxide 100 horse
  hits, Walnut 50 kills, Tundra 10 no-scopes, Brass 25 matches won.
- A camo can now count practice instead, for camos added later.
- Locked camos stay in the picker with their progress ("Woodland · 12/25
  headshots"). Stepping onto one tries it on and buzzes; nothing changes.
- Whatever you were wearing at the update stays on until you take it off.
- Something earned is marked "new" until you look at it, and announced on
  the results page under **Spoils**, with the airhorn.

**Knighthood**
- An honorific: Sir, Dame, Ser, or none (the default).
- A title, picked from the ones your record has earned: 14 of them, most
  against people, a few in practice. Everyone starts a Prestige Squire.
- Shown as "Sir Aldric, Noscope Paladin" in the Armory, the lobby room, the
  results and the main menu's badge.

**The Reins (rebinding)**
- The Tinkerer › Controls › BINDINGS: one key or mouse button and one pad
  input for each riding and match action. The menus' own controls stay put.
- Press the new key, button, stick or trigger. A clash swaps the two and
  says so. Esc cancels; Backspace or a pad's X puts one back; RESET ALL.
- Works from the pause menu mid-match. The prompts follow: "K — READY",
  "B — SKIP" for a pad player.

**Saves**
- `progression.json` is version 2, migrated on first boot; the version 1
  file is kept beside it as `progression.json.v1`.
- `settings.json` is version 3: the bindings, saved as changes only.

**Fixed along the way**
- A Duel's or a practice's results said "Rider" for the player.
- `tools/run_tests.sh` passed the menu and room checks even when they printed
  FAIL.

**Verified**
- `tools/knight_check.sh`, M16's done-when: 98 checks. A version 1 save migrates
  on boot and is kept; by pad, a profile is renamed on the on-screen keyboard,
  another made, made a Ser and seat 1's, a third struck out, and a fresh
  process finds all of it. Bindings rebound by pad survive a restart: the Up
  arrow rides a keyboard player's horse and W doesn't; the pad's Y rides a pad
  player's and RB doesn't. A real match of two people at 80 ms / 5% loss
  takes one rider to 50 kills: their Armory has Walnut earned, new and
  wearable; the other's says 49/50 and refuses it. A Duel tips a save over a
  practice title and the results announce it with the airhorn.
- `tools/run_tests.sh` passes in every section on 0.16.0: 190 scripts, 641
  gdUnit4 cases (56 new), the menu, room and knight checks, and every
  multi-process check. The 250 ms shot check that fell under its hit floor
  inside the suite at 0.15.0 passed this time. M8's armory check and M15's
  room check (titles now cross the wire with names) were also run on their own.
- `tools/menu_shots.sh` shoots 44 pictures now, the showcase whole, in
  close-up and with a locked camo tried on among them, and they were looked
  at. That found and fixed the horse clipped out of its own showcase (four
  action buttons squeezed the pane), a close-up too close to show the rifle,
  a tried-on camo staying on after leaving the tab, trimmed names in the
  pickers, and the Bindings columns out of line.
- The pad walks found two bugs no unit test could: stepping the Profile
  picker rebuilt the page under the d-pad press and moved the focus away,
  and a pad leaving Squire Up left nothing focused.
- Linux and Windows builds export. The Linux build hosts a room, a second
  copy joins it under its profile's name, and that copy's version 1 save
  migrates with its camo kept. The Windows build boots under Wine.
- `tools/run_tests.sh` truncated its own log when redirected to a file
  (`tee /dev/stderr` reopens the file); it now captures each verdict instead.

**Noticed**
- M8's armory check can't run with both riders on the starter camos: it
  waits for a camo other than the starters before it reads the paint, so it
  never does. The game is fine; the harness needs real camos (v0.15.0 too).

**Heads-up**
- The first run of 0.16.0 migrates your save. The test suite's boot did that
  to the real one; the old file is beside it as `progression.json.v1`.

**Owed**
- The Deck number, now owed a ninth time, with the showcase as a new thing
  to draw.
- Only a human can judge the titles and lines in `lines.json`.

## 0.15.0 - M15: the lobby room and the results (2026-11-13)

Open Field and Same Couch now meet in a lobby room, **the Pavilion**, before
they ride, and every match ends on a results page instead of a banner.

**The room**
- A full-screen page over the arena itself, with the horses waiting on the
  line behind it. There's no loading between the room and the match, so a
  rematch is instant.
- Your riders, the chairs, who's in the room and where they are (ready,
  reading the results, on the bench, watching), the rules, and the chat.
- READY for everyone. START for the host, once everyone seated is ready,
  then a 3 second countdown. Any change cancels it.
- The host edits the rules live. Everyone sees it and everyone is
  un-readied.
- The host can put a bot of any tier in any empty chair, or fill them all.
  A person who arrives to a full room takes a bot's chair.
- The host can show a player the door. They're barred from that room.
- Chat: fourteen quick lines, or type your own (Enter sends; a pad gets the
  on-screen keyboard). Mid-match, lines fade in at the lower left; you send
  from the room, the results or the pause menu. Late arrivals see what was
  said before.
- Join lists rooms on your LAN. The Host page can turn that off.
- Join a match already riding and you spectate: a cinematic camera, and
  LB/RB to ride along with any rider. You get a chair when it ends.
- The host leaving the room closes it: "The host fled". A host lost
  mid-match still hands over, and the new host keeps the room.
- Discord shows "In the lobby (3/4)".

**The results**
- Final score, a table of every rider's kills, headshots, no-scopes and
  horse hits, and callouts like "Horse's least favourite".
- In a room, everyone reads the same page, then goes back in on their own.
- Duel and practice offer Ride again, Change setup and Main menu.
- The last kill's killcam plays first.

**Menus**
- Host a Joust is now just the port, Show on the LAN, who's at this machine,
  and your addresses. The rules moved into the room, which opens on the last
  ones you rode.
- Same Couch goes from Squire Up straight to a local room.
- New flags: `--room` (a `--host` session as a room), `--lan=off`,
  `--name=`, `--name2=`. Without `--room`, `--host` and `--join` work as before.

**Fixed along the way**
- With a tooltip up, a pad's first Back did nothing (the tooltip ate it).
- The debug link released a departed player's last packets after they left.

**Verified**
- `tools/room_check.sh`, M15's done-when: four real arenas at 80 ms / 5%
  loss, 65 checks. Two joiners find the host's room on the LAN with no
  address given, sit down, chat, get un-readied by a live rule change, ride
  a 2v2, and all four peers read the same results (one digest), go back in
  and ride the rematch. A late joiner spectates, rides along, gets the bot's
  chair, is kicked, then barred coming back. The host closes the room and
  everyone lands on Join with "The host fled."
- `tools/run_tests.sh` on v0.14.0 and on M15 gives the same result in every
  section: 182 scripts, 585 gdUnit4 cases (30 new), the menu check (Host,
  Join and Same Couch now land in the room), and every multi-process check.
  One check failed identically on both: the 250 ms shot check fell below its
  own hit floor (8 of 12) inside the suite. Alone it passes on both, twice
  each, interleaved.
- `tools/menu_shots.sh` shoots 35 pages now, room and results included, and
  they were looked at. That found and fixed results rows that wrapped out of
  their columns, quick chat printed bigger than typed chat, a "press any key"
  prompt showing through the room, and the chat feed sitting on the debug
  readout.
- Linux and Windows builds export. The Linux build hosts a room and a second
  copy joins it; the Windows build boots under Wine.

**Noticed**
- Bot against bot in 2v2, on a fixed supply, barely ends: the seconds'
  shields soak up nearly every shot. That's balance, not M15, and worth a
  look.

**Owed**
- The Deck number, now owed an eighth time, unchanged from 0.14.0.
- Only a human can judge the room's music and the mix.

## 0.14.0 - M14: the main menu, generated, over a live joust (2026-11-13)

The old lobby panel is gone. The game now opens on an intro (the emblem slams in,
an airhorn, the wordmark in a rainbow outline), then a main menu over two bots
jousting live in the real arena. Everything the game could do at 0.13.6 is
reachable from the menus alone, on a pad.

**The look**
- Two pixel fonts: a chunky "gamer" face for buttons and text, and a
  blackletter for page titles. Both are generated from glyph tables in
  `tools/fonts/`.
- Plaques of wood and brass, stone panels, parchment fields, chain-mail locked
  tiles, rope sliders with shield grabbers, hitmarkers where the focus lands,
  button glyphs for keyboard and both pad styles. All drawn by
  `tools/gen_ui_art.gd`.
- Menu music: a fanfare-and-lute loop that drops into wobble bass on the bar
  when the attract joust lands a kill. Plus an airhorn, a hitmarker tick, a
  "denied" buzz, the intro slam and a sparkle. All from `tools/gen_audio.py`.
- Every word the menus say is in `resources/ui/lines.json`, including 42
  splash lines and the locked-tile jokes. They are drafts: prune or reword
  them there, no code needed.

**The pages**
- RIDE ALONE: Duel against a squire, knight or champion. Story and Tourney
  show locked.
- THE LISTS: Same Couch (claim chairs, then rules), Open Field (Host with the
  full rules, a port and this machine's LAN address; Join with an address,
  a port, starred hosts and recent ones). Ranked shows locked.
- TRAINING YARD: The Pell, Moving Targets, Sparring (a bot that shoots back,
  free ammo, no end) and Custom (every rule, remembered).
- THE ARMORY: today's Armory on a page, drivable by pad.
- THE TINKERER: Controls, Audio, Display, Gameplay & accessibility. New:
  invert Y, toggle scope, six volume sliders, window mode, render scale,
  vsync, frame cap, quality, menu background, text size, plain font,
  colour-blind lanes, reduced flashing, intro on/off. Shared with the pause
  menu, which is restyled.
- RAGE QUIT asks first. Back on the main menu opens it, never quits.
- A pad types through an on-screen keyboard.

**How it behaves**
- Leaving a match lands on the page you launched it from, last pick focused.
- A join that fails returns to Join with the reason. It used to strand you
  in an empty arena.
- Duel, Practice and Same Couch are closed sessions: loopback only, no port
  on the LAN, nobody can join. `--solo` is closed too; `--host` and Host
  still listen.
- Discord says which page you're on.
- Command-line flags (`--host`, `--join`, `--solo`, `--profile`) still skip the
  menus, once per run. The boot report moved behind F3.

**Easter eggs**: four, not listed here.

**Verified**
- `tools/menu_check.sh`, M14's done-when, in three parts:
  - 33 generated files (fonts, menu art, menu sounds) regenerate byte for byte.
  - A pad-only walk, 108 checks. Nine rides out of a running attract joust:
    Duel, The Pell, Moving Targets, Sparring, Custom, Same Couch, Host, Join,
    and a join to a dead port typed on the on-screen keyboard. Each one lands
    with the rules its page promised. The closed sessions hold only a loopback
    socket; Host listens on the LAN; the failed join comes back to Join saying
    "connection refused".
  - Two windowed runs, 78 checks. 21 settings changed by pad; all 22 found
    after a restart, on their bus, the window, the frame cap, the views, and
    the player's own aim and scope.
- `tools/run_tests.sh` end to end, every section green: 168 scripts, 555
  gdUnit4 cases (19 new), the menu check, and every multi-process check
  including migration, bots and the ride and shot sweeps from 0 to 600 ms.
  The net harnesses are unchanged, and pass with M14's changes to NetClock
  (closed sessions, an offline peer after closing) and to seating (a host
  with nobody at it takes no chair).
- Linux and Windows builds export. The Linux build boots to the menus with
  the attract riding; the Windows build does too, under Wine.
- `tools/menu_shots.sh` photographs 29 pages at 1280×800, and they were
  looked at. That found and fixed an overprinted main menu, a tile drawn as
  tall as the screen, a missing glyph on the keyboard, and two buttons that
  looked focused at once.

**Owed**
- The Deck number, now owed a seventh time, with a new arm: the main menu
  with the attract joust behind it. On a Deck, from an exported build:
  `./QuickscopeJousting.x86_64 -- --profile-menu=20` and the same with
  `--greybox`. If it misses 60 Hz, Settings › Display › Menu background:
  Still is the fallback.
- Only a human can judge the music and the mix.
- The blackletter reads as medieval but not yet as hard textura. It's one
  text table to sharpen.
- Sometimes a run ends with "N resources still in use at exit": a sound still
  playing as the process quits. It predates M14 (the commit before shows it in
  1 of 3 arena runs); the menu music makes it likelier. Cosmetic.

## 0.13.7 - M14-M16 planned: a real main menu (2026-11-13)

A design session, not a build. No code changed. What changed is the plan for
the menus, written up as `docs/UI_FLOW.md`, plus two locked decisions and three
milestone rows in `docs/DESIGN.md`.

**What the menus will be**
- Full-screen pages, using nOSS's page framework, over two bots jousting
  live in the real arena. A skippable intro sting plays first.
- The main menu: RIDE ALONE, THE LISTS, TRAINING YARD, THE ARMORY,
  THE TINKERER and RAGE QUIT, each with a plain subtitle underneath.
- Tone: an even mashup of the medieval and the MLG in every element. This
  is the one exception to the pageant being played straight. Includes
  hitmarkers, an airhorn, rotating splash text, easter eggs and
  "Sir xX_Name_Xx".
- Pixel fonts, surface textures, button glyphs and a menu music loop, all
  generated from numbers in this repo. Nothing is downloaded, which
  extends M12's decision to the UI.

**What each page will do**
- Single player: Duel against a bot of your chosen tier. Story and Tourney
  are shown locked.
- Multiplayer: couch play, and online host/join with recent addresses,
  favourites and a port field. Ranked is shown locked until matchmaking
  exists.
- Practice: one-press drills plus a Custom page with every rule.
- Settings: audio, display and accessibility, shared with the pause menu.
  Rebinding comes at M16.
- Offline play stops listening on the network.

**Split three ways**
- M14: the look, the framework, and every page wired to what the game
  already does.
- M15: a lobby room for online and couch play (seats, ready, chat, kick,
  per-chair bots, LAN discovery), a results page, and late joiners
  spectating.
- M16: the Armory rework (rider showcase, unlocks, knighthood titles, more
  profiles) and key/pad rebinding.

**Not done, by design**
- Nothing was built. Each milestone starts with its own short question
  round.
- The Deck number is still owed.

## 0.13.6 - Discord shows what you're playing (2026-11-12)

With Discord open, your profile now shows Quickscope Jousting: the lobby or the
Armory, or in a match the mode, the round and the score, how many are riding
and for how long. It is nOSS's Rich Presence (its D186) ported across, and it
brings the first native code into this project.

Verified:
- `tools/run_tests.sh` end to end, every section green: 136 scripts, the new
  Discord check, 536 gdUnit4 cases (11 new), and every multi-process check
  including `migration_check` after 0.13.5's fix.
- All three builds link: Linux debug, Linux release, and Windows release
  cross-compiled.
- The Discord check passes three ways: with Discord's library, with it set
  aside (SKIP), and with the extension unbuilt (SKIP, scripts still compile).
- Live, with Vesktop running: the lobby, a solo match against knights and a
  two-process online duel each logged `Discord status: shown`, with the strings
  above.
- The Linux export loads Discord's library from beside the binary and is shown
  the same way.
- The Windows export loads its `.dll` under Wine in a throwaway prefix, and
  logs Discord's refusal, since Wine has no Discord. The `.exe` carries the
  logo as its icon.
- Not run: `tools/perf_check.sh`. Its only change is the `--no-discord` flag,
  which was checked on its own.

**What it shows**
- `In the lobby` / `In the Armory` on the menus, timed from launch.
- In a match, `Online 2v2`, `Splitscreen 1v1` or `Practice 1v1 · Knight bots`
  over `Forming up`, `Round 3 · 2–1`, then `Won 3–1` or `Lost 1–3`. The score is
  always your side first, and the timer restarts with the match.
- A party size (`2 of 4`) once two or more people are in it. One player alone
  is not a party.
- **Never** an address, a peer's name or a camo. The tests pin that down.
- Always on: there is no switch in the game, by choice. Closing Discord turns it
  off; so does `--no-discord`. `--discord-log` prints each status as it is sent.

**How it works**
- **Presence only.** The Discord Social SDK's `Connect()` is never called, so
  there is no login, no token and no account handling. The Discord app already
  running here publishes what it is handed. That also works with Vesktop, which
  is what this machine runs.
- `qsj_native` is a C++ GDExtension ported from nOSS's
  `native/src/discord/`. It declares the ~30 C entry points it needs and
  `dlopen`s Discord's library at runtime, so the build needs no SDK.
  - A missing library means presence is off, and nothing else changes.
  - A missing extension means the same. The scripts still parse, because the
    autoload reaches the native class through `ClassDB.class_call_static` rather
    than by name.
- One thing nOSS doesn't have: the presence callback keeps Discord's answer. The
  game logs it once, as `Discord status: shown` or `not shown (why)`, which is
  how a run tells "the library loaded" apart from "Discord took it".
- The `Discord` autoload reads the current scene every 2 s and pushes only on a
  change, inside Discord's rate limit. No game script reports anything to it.
  - It stands down on a headless run, and on any scene that is neither the
    boot screen nor an arena.
  - So no check publishes anything. `tools/perf_check.sh`, the one windowed
    check that runs the real game, passes `--no-discord`.

**The logo**
- `resources/branding/logo.png`: a heater shield split down the middle in the
  two lane colours, a duplex scope reticle over it, and a lance and the M200
  crossed behind.
- It is the Discord picture, the window icon and the `.exe` icon.
- **Upload it** in the Developer Portal under Rich Presence -> Art Assets, named
  `logo`. Until then Discord shows the status without a picture.
- Drawn by `tools/gen_logo.gd` on the CPU from the game's own colour constants.
  `tools/forge_check.sh` regenerates it and compares the bytes, as it does the
  models.
- Looked at, not just checked, at full size and at 64, 32 and 16 px. It took
  three drafts: the lance's guard read first as a club, then as an arrowhead,
  and the crossed lance and rifle ran into the corners Discord rounds off. At
  16 px it is a red and blue shield, which is still this game.

**The toolchain** (all inside the project; see `INSTALLED_SOFTWARE.md`)
- godot-cpp 10.0.0-stable as a submodule, cloned from nOSS's copy. SCons 4.11.1
  in `.venv/`, the only download. LLVM MinGW copied from nOSS for the Windows
  `.dll`. Four files of the Discord SDK extracted from the zip in `~/Downloads`.
- `tools/setup_native.sh` sets all of it up on a fresh checkout and builds.
  `tools/setup_dev.sh` now calls it.
- `tools/build_native.sh` builds one target.
- `tools/export.sh` builds the release extension for each platform before
  exporting, and puts Discord's licence notices beside its library.
- **One difference from nOSS, forced by the folder name.** godot-cpp pastes
  `mingw_prefix` into the compiler command unquoted, and "Quickscope Jousting"
  has a space in it. The Windows build puts LLVM MinGW on `PATH` instead.

**Docs**
- `docs/DESIGN.md`:
  - The Language row now allows a native extension where a library leaves no
    other way. It still says GDScript otherwise.
  - A new Discord row.
  - `native/` in the tree.
  - A Verification entry.
- `ATTRIBUTION.md`: the logo, plus a new section listing the code from
  elsewhere that ships: netfox, godot-cpp and Discord's library. Its headline now
  says what it always meant: no art or sound is downloaded.

## 0.13.5 - migration_check judges what the survivor received (2026-11-12)

`tools/migration_check.sh` went red intermittently on its 250 ms arm, with a
wound and a round "erased" across the handover. 0.13.4 recorded it as the fault
0.13.2 fixed, come back. It was not, and the migration lost nothing: the check
was holding the survivor to a heartbeat that had never left the dead host. No
game code changed. This is the check, its harness, and the docs that describe
them.

**What was happening**
- The debug link is `LatencyPeer`, which delays a packet by holding it in the
  *sender's own process* for the one-way delay. The SIGKILL that ends a host
  takes that queue with it: the last 133 ms of traffic on the 250 ms arm, the
  last 48 ms on the others.
- The reference was the last ACCOUNT line in the dead host's log. 0.13.2 had
  already tied that line to heartbeats rather than to every change, and called
  what was left over "the sub-tick window between a change and the kill". It
  was the whole outbox.
- The kill lands up to a second after the host arms. A change in the host's
  last 133 ms was in its log but in nobody's snapshot, so the successor was
  failed for not having it. That is three times likelier at 250 ms than at 80,
  which is why the far arm was the one that went red.
- Both logs left by the report fit that and nothing else. In each, every survivor
  held exactly the host's second-to-last line, and the successor's `after` was
  identical to its `before`. In the second, all three survivors, each on its own
  link, were missing the same one event, which 5% loss cannot do. 0.13.2's fault
  looked different: it corrupted state the successor *had*, so `before` and
  `after` disagreed.
- Reproduced on demand before changing anything. `ARM_POLL=0.05` kills each
  host within a frame of it arming, and with that, four of the five judged arms
  failed in one run, the 80 ms ones included. Every successor was one change
  behind and uncorrupted.

**What the check holds a successor to now**
- Each ACCOUNT line is stamped with the tick its heartbeat went out on and the
  wall clock. The successor reports the tick of the snapshot it held when the
  host died (read before `assume_authority` rebases that object in place).
- It must reproduce *that* heartbeat's line field for field. This is what
  catches a corrupting handover, the 0.13.2 class of fault.
- Any newer change it is missing must have been sent within the outbox window
  of the kill: one-way delay plus jitter plus 100 ms. Anything older had left
  the host, and missing it fails as "the heartbeat path dropped it". This is
  what catches a heartbeat path that loses things.
- When a change *was* still in the outbox, the check says so rather than
  excusing it silently: `1 newer change(s) were still in the dead host's
  outbox, the first sent 37 ms before the kill`.
- The host arms one window after the first heartbeat carrying damage, not on
  the tick it went out. The survivors have certainly been sent the damage
  before the kill, so the guarantee that a migration is judged on something
  still holds.
- The 100 ms slack is two frames by measurement plus headroom: `LatencyPeer`
  polls ENet *before* releasing what is due, so a released packet reaches the
  socket a frame later. Too small fails a correct migration, which is this bug;
  too large only blunts the freshness bound, and it stays far inside the
  half-second heartbeat cadence a dropped heartbeat would leave behind.

**Also**
- `ARM_POLL` (seconds, default 1): how often the shell looks for the host to
  arm. 0.05 is the worst case for the outbox and the way to reproduce this.
- The old comparison is gone (`last_account`, `accounts_agree`). One judge
  reads both logs. A judge that crashes without saying FAIL is reported as a
  failure, so silence cannot pass.

**Verified**
- Before the fix, `ARM_POLL=0.05`: one run, four of five judged arms red, every
  successor one change behind with `before == after`.
- After the fix: five full runs, all `MIGRATION CHECK PASS`. Three were at
  `ARM_POLL=0.05` and two at the default poll, and all 25 judged arms carried
  field for field. One run caught the race in the act: the far host fired again
  after arming, and the check reported the change as still in the outbox, sent
  133 ms before the kill, instead of failing on it. That a change 133 ms old had
  not arrived is the measurement behind the slack.
- Negative control: survivors made to ignore every heartbeat after their third.
  The check fails as it should, "missing a change the host sent 934 ms before
  it died ... the heartbeat path dropped it" (902 ms on the teams arm, against
  a 148 ms window). Reverted.
- The judge's eight branches were checked against hand-built logs: current,
  in the outbox, dropped, corrupted, a restarted hosting epoch, no window line,
  no report, and a crash.
- `tools/run_tests.sh` end to end: 132 scripts compile, 525/525 gdUnit4
  cases, every section passes, boot reports v0.13.5.

## 0.13.4 - the rifle is the rifle the plan named (2026-11-12)

`docs/DESIGN.md`'s first paragraph has named the **CheyTac M200 Intervention** as
this game's rifle since M0, and for thirteen milestones the model was a generic
walnut-stocked bolt gun that shared none of its silhouette. This is the geometry
inside `KitArt.rifle()` replaced with the rifle the document always meant.
Nothing in the simulation changed: the muzzle, the sight, the bore offset and
the hit volumes are the numbers they were.

Verified: `tools/run_tests.sh` end to end - 525 gdUnit4 cases and every section
but one - `tools/pageant_check.sh` with the drawn muzzle still on `MUZZLE_Z`,
`tools/shot_check.sh` across the whole sweep to 600 ms, `tools/perf_check.sh`
A/B against `28f0a5f`, and the rifle looked at in a rendered side elevation and
a three-quarter view rather than only measured - because every check in this
repository can pass on art that is wrong.

**`tools/migration_check.sh` fails, and this change is not why.** The `far` arm
at 250 ms round trip: `ammo [2, 2]` becomes `[3, 2]` and a wound is erased,
which is word for word the fault 0.13.2 describes fixing. Stashing everything
below and running the same check on a clean `28f0a5f` fails identically, so it
is pre-existing; v0.13.3 reported the suite green at that same commit, so it is
also intermittent - consistent with 0.13.2's own note that the latency decides
an ordering and "both orderings happen". It is written down here rather than
left as an unexplained red check, and it is not fixed here: it is `RoundFlow`
and host migration, and nothing to do with a rifle's geometry.

**What an M200 is, in the order it reads at range**
- A fat ported muzzle brake. A long stepped heavy barrel. An aluminium chassis
  instead of woodwork. A box magazine standing proud under the receiver. A
  separate pistol grip. A skeleton buttstock with an open gap through it.
- All six are there now, and there is no wood anywhere on the rifle, because
  there is none on that one. `WOOD` is gone from `kit_art.gd` with the fore-end,
  the wrist and the butt it coloured. `docs/DESIGN.md` asks for the contrast of
  a modern rifle in a medieval world; that comes from the rifle being modern,
  not from it being half-timbered.
- Flutes are the one signature that is *not* modelled. A flute is a groove, and
  additive primitives cannot cut one. Three barrel diameters stepping down read
  as a heavy target barrel from the side at two meshes, where a ring of fake
  flutes would cost six for pixels nobody resolves.

**The brake is a sleeve over the barrel, not the end of it**
- `tools/pageant_report.gd` reads the mesh named `Barrel` and fails the build if
  its tip is more than 2 cm from `MUZZLE_Z`, because the drawn muzzle has to be
  where a tracer leaves. Butting a brake onto a shortened barrel would have
  moved it 12 cm and failed that check.
- A real brake is threaded onto a muzzle with the bore running through it, so
  modelling it as a sleeve over the barrel's last 12 cm is both what the rifle
  looks like and the only shape that keeps the check green. The reason is
  written at `BRAKE_FROM` rather than only here.

**The camo line moved from wood-against-metal to furniture-against-chassis**
- The old rule put paint on the barrel and the scope and kept it off the
  woodwork, on the grounds that a painted walnut stock is a different object.
  With no walnut left, that rule would have rendered the fore-end and the whole
  buttstock in plain gunmetal under every camo - which is most of what you see
  of a rifle from the side.
- So the line is where the real one is: the aluminium takes the finish, the
  polymer and steel furniture do not. Paint now covers the barrel, brake, scope,
  objective bell, turrets, receiver, rail, fore-end, stock struts and cheek
  piece; the grip, trigger, magazine, bolt, brake ports, rings, ribs and bipod
  stay dark. More of each camo is visible than before.
- What has not changed is *why* there is a line: a camo is legible on an object
  5 cm across only if something on it stays dark.

**The 7-degree scoped-view rule is weaker than it reads, and that is what paid
for the brake**
- M12 placed the rail and the bipod by one rule: nothing within 7 degrees of the
  sight axis, because that is half of `fov_scoped` and anything inside it is
  drawn across the player's sight picture.
- It has not been load-bearing since M11. The whole rifle is on its owner's body
  cull layer and `CameraRig.hide_own_parts_blend` drops it at a scope blend of
  0.25, so at full scope the rifle is not drawn at all - and at 0.25 the camera
  is still most of the way out on the third-person orbit. The committed barrel
  and breech have always sat inside that cone anyway: a bore 6.2 cm under the
  sight line is 1.8 degrees off it at the muzzle.
- So the brake, the objective bell and the scope turrets sit where the real
  rifle has them, near and above the sight axis. The rail and the bipod keep
  M12's numbers regardless - they are good numbers and nothing about an M200
  wants them moved.

**Both ends of this rifle are nailed down, which is why the stock is short**
- An M200 is 54 per cent barrel. Inside a 1.5 m envelope with the sight at the
  origin, that leaves 0.22 m of stock where the real rifle has 0.33.
- `BUTT_Z` cannot grow to fix it: at +0.2 the pad clears the rider's 0.32 m
  torso capsule by about 7 cm, and by +0.34 it is inside its chest. So the
  skeleton's open gap carries the read instead of the stock's length - which is
  the right trade anyway, since the hole through the stock is what the rifle is
  identified by from the side.

**What it costs**
- 33 meshes and 488 triangles, against 19 and 276 for the rifle it replaces. A
  dressed mount carries two and went from 2,634 triangles to 3,058, against the
  7,000 `tools/forge_check.sh` holds it under.
- Draw calls went from 166 to 169 at one viewport and from 285 to 320 at two,
  with mean frame time unchanged at 6.2-6.3 ms. **That is a desktop RTX 3080 and
  says nothing about a Deck**, which is what `docs/DESIGN.md` actually targets;
  the Deck numbers are still owed, as they were before this.
- Measured with `ART_DEBUG=1`, which bills every mesh on a mount, rather than
  estimated. The class comment carries the measured numbers, not the guess that
  was written beside them first.

## 0.13.3 - the menus speak, and the lists sound like stone (2026-11-12)

Four sounds have been in the build since M11, generated, committed and pinned
for byte-identical regeneration, and nothing played any of them. v0.13.2 wrote
the gap down in `sound_bank.gd` rather than closing it, because deciding when a
sound fires is a design decision and not a fault. **This is that decision, and
one of the four turned out to be pointing at the wrong object**: the sound is
called `hit_wood`, the thing a round actually hits down the middle of the lane
is the lists, and the lists are stone. Verified: `tools/run_tests.sh` end to
end - 21 of 21 sections and 525 gdUnit4 cases - `tools/pageant_check.sh`'s five
sections with 24 sounds regenerated byte for byte, `tools/shot_check.sh` A/B
against `v0.13.2` across the design's own sweep, and a six-pass run read back
out of the cue log.

**The four that were never played, and where they now play**
- `UI_MOVE` and `UI_CONFIRM` are the menus - the lobby, the armory, the pause
  menu and the in-arena roster. One helper, `UiSound`, decides what a move and
  a confirm sound like, because the three screens were built at three different
  milestones and wire their controls three different ways.
- `SNORT` is the horse: on the line as a round forms, again as it picks up into
  a gallop, and on a slow cadence while it stands between rounds.
- `HIT_WOOD` is a round into the outer rails, which are a wooden fence.
- `HIT_STONE` is new, and is a round into the lists.

**A round striking the tilt did not make no sound - it made the wrong one**
- The note in `sound_bank.gd` said the tilt was silent. It was not. Every solid
  in the arena resolved as `ZONE_WORLD`, and `SoundBank.impact_for` answered
  that with `hit_ground`, so the stone barrier thudded like turf. That is worse
  than silence and harder to notice: nobody files a bug about a sound that
  plays.
- `ArenaDressing` has said which is which since M13 - "The lists: the tilt
  barrier, in stone" and "The outer rails: a wooden fence on top of the solid
  box" - and the arena is drawn that way. The audio was the only layer that
  still thought the arena was one material.
- `StaticWorld` already built an id for every box (`ID_TILT`, `ID_RAIL_LEFT`,
  `ID_RAIL_RIGHT`, `ID_GROUND`) and `consider()` threw it away. It is carried
  now, through a new `surface` field on `Hitboxes.Hit`, and out on the resolved
  shot.
- **Beside `zone`, not folded into it.** A `ZONE_WOOD` and a `ZONE_STONE` would
  have reached the ear for free, since the zone already crosses the wire - and
  would also have walked into every `match zone` in the damage and scoring
  paths, where a case nobody added means a world hit quietly reading as
  something else. `ZONE_WORLD` still means exactly what it meant.
- The key rides out only on a world hit that named a surface, so no rider hit
  and no miss pays for it. `tests/net/pageant_check.gd` counts the two new
  sounds as a round arriving, which it would otherwise have become stricter by
  omitting.

**The menus had nothing to play through**
- The only `AudioMixer` in the game was the arena's, built and destroyed with
  the match. The lobby and the armory run before a match exists, so they were
  silent whatever they were asked to do - `Boot` only ever called the static
  `set_level`. `Boot` owns a mixer now. Building the buses twice is not a
  problem: `_build_buses` finds them by name and no-ops if they are there.
- **An offline pause really freezes the tree, and a voice under a frozen node
  does not play** - so the one menu that exists over a running match was the
  one menu that could not have been heard. `AudioMixer` is
  `PROCESS_MODE_ALWAYS` now, as `PauseMenu` already was. Its delayed cues still
  wait for the match: a rifle report crossing 400 m of lists is the world
  talking, and the delay it counts down is distance rather than wall time.
- **A move is silent while the mouse is down.** Clicking a button gives it
  focus and then presses it, so without that the mouse makes two sounds where a
  pad makes one.
- The sliders are deliberately left out. `value_changed` fires about
  seventy-seven times in one drag, which is the count v0.13.2 measured while
  chasing something else through the same signal.

**Three things ask one horse to snort, and two of them are 500 ms apart**
- `round_start_ms` is 500, so the snort on the line and the snort at the charge
  would land on top of each other on every first pass, and the sound is 0.34 s
  long. Rather than drop a trigger, one horse cannot snort twice inside 1.5 s.
  The line gets one snort; every pass after a turnaround gets its own. Measured
  over a six-pass run: 22 snorts from one round start, which is the turnarounds
  doing the work.
- All three are read off replicated state - a speed edge and a cadence counted
  in `NetworkTime.tick` - for the reason the hoofbeats are. A frame timer here
  would have been the first cue in this game that the pageant harness could not
  reproduce.

**The new sound is generated, like the other twenty-three**
- `hit_stone` is `hit_wood`'s opposite number in `tools/gen_audio.py`: higher,
  shorter, inharmonic, with dust off it instead of a splinter and no ring at
  all. 3.9 KB, 0.09 s.
- Each sound is seeded from its own name by `crc32`, so adding one cannot
  perturb another's bytes - all 24 still regenerate byte for byte, which the
  pageant check asserts by regenerating them and diffing the md5 listings.

**The shot path was measured, because it is the one that was touched**
- Adding a key to the resolved shot grows what goes over the wire, and a
  cosmetic-looking change has moved the bullets in this repository before.
  `tools/shot_check.sh` across the design's own sweep gives **184 / 164 / 144 /
  109 / 59 ms** of spare rewind window at **0 / 40 / 80 / 150 / 250 ms** round
  trip - the same five numbers as the commit before it - with no unexplained
  divergences at any step.
- The one clamped rewind at 250 ms rtt is **not new**: `v0.13.2` clamps exactly
  one there too, on the same 59 ms of spare window, and it changed no outcome
  in either. That arm is thin by design and the guard tolerates two.
- At 500 ms round trip - twice the lag-compensation window and outside the
  sweep entirely - the rewind is clamped hard and the check fails. It fails the
  same way before this change. `CLAMP=1` is the mode that exists for that case.

**What this did not change**
- No sound crosses the wire. `ArenaAudio` is still a listener: every cue is
  derived from signals the simulation already broadcasts and state every peer
  already has.
- A machine with no window still loads no sound files at all. `AudioMixer`
  returns before touching `SoundBank` when it is headless or dry, and nothing
  here warms a stream ahead of time - which is the rule M8 paid for.
- **This supersedes the second half of v0.13.2's "Dead code, and one gap left
  open deliberately".** That paragraph is accurate about the state it
  described and is now out of date in two ways: the four sounds are wired, and
  its claim that the tilt made no sound was wrong.
- The Deck number is still owed.

## 0.13.2 - the review pass (2026-11-12)

A review of the whole project before the next milestone, and what it found. One
item was a real fault: **host migration lost match state at 250 ms**, repeatably,
which falsified M9's own done-when. The rest were an input leak either side of
the pause, an anti-cheat bound with netfox's setting written into it as a
literal, **two checks that failed intermittently in the gate every milestone
runs**, nine check scripts that orphaned processes when interrupted, and
documentation that had drifted from the tree. Verified: `tools/run_tests.sh` end
to end - which is itself what turned up the second flaky check - 516 gdUnit4
cases, `tools/migration_check.sh` run against both the fault and the fix, and
`tools/pause_check.sh` run six times over.

**A re-ridden pass handed back a round it had already fired, and erased a wound**
- `_advance_reform` sets `_supplied_tick` so that the pass the pair are about to
  ride again is not supplied when it charges. That line is host-only - the
  function returns early on a client - and it is followed by
  `_publish_timeline()`. Every client then applied that CHARGE boundary for
  itself, found it unvisited and supplied it: `ammo [2, 2]` became `[3, 2]`. The
  same inherited-boundary path calls `Mount.clear_condition`, so
  `wounds [0, 0, 1, 0]` became `[0, 0, 0, 0]`.
- `_adopt_boundary_guards` already described this failure in its own comment -
  "hands out a fresh pass's ammunition and can wipe the wounds it just restored"
  - and guards against the *inherited* entry on every peer. What it could not
  guard against is the *new* entry the new host schedules, because until now
  only that host knew the pass was a re-ride.
- So the fact travels with the timeline instead of sitting in one peer's
  variable. `RoundFlow.Entry` carries `inherited`, the re-form's CHARGE is
  scheduled with it set, and `_apply_pass_supply` and `_apply_round_boundary`
  adopt such a boundary rather than applying it. `MatchState.FORMAT` is 8.
- **Only the 250 ms arm ever failed**, which is why nine milestones of 80 ms
  runs did not show it: the latency decides whether the restored snapshot lands
  before or after that CHARGE is scheduled, and both orderings happen.

**The pause leaked input in both modes, by opposite mechanisms**
- Offline, `InputDevice.suspended` refuses what the readers ask, and the reason
  no edge fires on the way out is that the poll keeps recording the hands rather
  than zeroes - its own comment says so. A solo pause freezes the tree, which
  stopped that poll, so a trigger held under the menu read as unheld-then-held
  on the first frame after the gate lifted and fired a shot nobody asked for.
  The device is `PROCESS_MODE_ALWAYS` now, which is what the comment assumed all
  along.
- `tools/pause_check.sh` never calls `NetClock.freeze()` in its input section:
  it drives `suspended` directly on a running tree, so it only ever tested the
  configuration that works - and so did its control arm. Three gdUnit4 cases pin
  the invariant and the shape of the fault instead.
- Online the tree is not frozen, and only the mouse branch of
  `_unhandled_input` asked whether the menu was open. `R` restarted the round,
  `B` added a bot, and the any-key readiness floor answered, all from inside an
  open menu. One `return` at the top of the function covers every key, and the
  mouse branch's own check went with it.

**An anti-cheat bound with a project setting written into it as a literal**
- The origin and speed slack in `_resolve_authoritatively` bounded the shooter's
  claim by `lead + 2`, where the 2 is netfox's `rollback/input_delay`. All eight
  harnesses under `tests/net/` already derive that quantity from
  `NetworkRollback.input_delay`, so raising the setting would have left both
  bounds too tight and refused honest claims, and lowering it would have left
  them too loose and widened what a client may claim about its own position -
  with the tests passing either way. Both read the setting now. No behaviour
  changes at the current value.

**A check that failed about half the time at the top of its own sweep**
- `tools/shot_check.sh` required that no rewind be clamped below 600 ms rtt, on
  the reasoning that a shooter's view time trails the host by about its one-way
  delay. True of the mean, not of the tail: a rewind also has to cover the input
  delay and the wait for the next 30 Hz snapshot, which is about 191 ms of the
  250 ms window at `DELAY=125`, so 8 ms of jitter or one dropped snapshot
  carries a single rewind past the cap. Run twice at the same seed it failed
  once and passed once.
- The guard states its margin now - the spare window, and two clamps tolerated
  once that drops under 100 ms - and in exchange it **asserts** what was
  previously only printed: that a clamped rewind inside the sweep must not have
  changed a shot's outcome. In every failing run, none had.

**And the same fault in `pause_check.sh`, found by the verification run itself**
- The online section required the two peers' `end_tick` to be *equal*. Each peer
  finishes `_after_ticks` after its own thaw, and only the pauser has a menu -
  the watcher never pauses - so the two derive that tick from their own clocks.
  They land one apart often enough to matter: twice in six runs.
- Nothing it was protecting was ever in doubt. The same failing runs had both
  peers riding, neither frozen, and their two accounts of both riders agreeing
  to within 0.30 m against a 3.0 m bound - and 0.30 m *is* one tick at riding
  speed. The check already lets the two menu windows differ (179 and 173 ticks
  in one failing run), flooring them rather than matching them.
- It tolerates a one-tick gap now and fails loudly on anything larger, or on a
  peer that reported no end tick at all. Six consecutive runs after the change.
- Both of these are the same mistake and worth naming as one: an exact
  assertion on a jittery quantity, sitting beside the substantive claim it was
  standing in for. A gate that fails for reasons unrelated to correctness is one
  people learn to re-run rather than read, which costs most in a project whose
  checks are otherwise this good.

**Nine check scripts left headless Godot processes holding their ports**
- Only `ride_check.sh` and `shot_check.sh` had a `trap`, and theirs killed the
  proxy and not the two engines. Ports are fixed literals with no free-port
  scan, so an interrupted run made the *next* run fail for a reason that looks
  nothing like the cause. All fifteen scripts trap `EXIT INT TERM` and kill
  their children now. This was not hypothetical: it happened twice during the
  review.

**Documentation that had drifted, including a line the player reads**
- The boot screen said `M11 - the art pass, the sound and the herald` three
  milestones after M11. It takes `application/config/description` from
  `project.godot` now, because a milestone name in code has nothing to keep it
  honest.
- `docs/DESIGN.md`'s project structure named five files that do not exist and
  omitted fourteen that do. `shield.gd`, `bone_pose.gd` and
  `remote_rider_view.gd` are explained as what actually happened to each;
  `steam_transport.gd` and `snapshot.gd` stay, both already labelled unwritten.
  The omissions are listed, so a file missing from the block now means "no
  decision to record" rather than "forgotten". `resources/art/` no longer claims
  to hold the three CC0 packs M13 deleted.
- `hitboxes.gd` cited `scenes/rider/rider.tscn` as the source of truth for the
  volumes a shot resolves against. That scene was M1's single-scene rider,
  nothing has loaded it since M5, and the relationship reversed at M12 - the art
  is built from these constants now. The scene is deleted and the comments say
  which way round it goes.
- `match_rules.gd` still said there was no lobby, which `lobby.gd` quotes as
  history. `rider_view.gd` still promised M11 would swap its greybox meshes.

**Dead code, and one gap left open deliberately**
- Gone: `scenes/rider/rider.tscn`, `ArenaAudio._after()` (no call sites), and
  `LocalProgressionStore._opened` (written, never read).
- `SNORT`, `HIT_WOOD`, `UI_MOVE` and `UI_CONFIRM` are generated, committed and
  pinned for byte-identical regeneration, and nothing plays any of them: the
  menus are silent and a round striking the tilt makes no sound. Wiring them up
  changes how the game sounds rather than fixing a fault, so `sound_bank.gd`
  records the gap and leaves it.

**Two smaller things in the pause menu's settings**
- Moving any of the four sliders pushed the file's master volume to the bus, so
  dialling in the field of view undid `--mute`. The level is only touched when
  the volume is what moved.
- Every slider *step* ran a full atomic save - temporary, read back, parsed, two
  renames - so one drag of the mouse slider was about 77 of them, and an
  unwritable path said so 77 times. Settings apply live and are written on the
  way out of the menu and on both ways out of the match, which keeps the promise
  that a player who dials something in does not lose it.

**Drawn where it was, not where it is**
- `Rider.apply_seat_transform()` read the live `NetworkTime.tick` while being
  called from inside `_rollback_tick`, and the seat offset is not a constant - it
  answers with the primary's offset once the pair have reseated. A tick being
  resimulated therefore drew the seat where it is now. Only the drawing was
  affected, since the volumes a shot resolves against take their own tick, but
  that is the one disagreement `pose_at` exists to prevent. It takes a tick now,
  as does `Mount.apply_transform`.

**What the review did not change**
- The architecture. All four of M1's load-bearing netfox corrections still hold,
  checked against the code rather than taken from the note that records them.
- The Deck number, which has been owed since M4 and cannot come from a desktop
  run. `tools/perf_check.sh` is still outside `run_tests.sh` and still unrun.

## 0.13.1 - Escape opens a pause menu (2026-11-12)

Escape used to hand the mouse back, and Escape again quit the game outright -
game code, not the window manager, and the arena's own comment admitted the
two-press guard was standing in for a menu that did not exist. This is that
menu: **Ride on, Settings, Leave the match, Quit to desktop**, on Escape and on
the pad's Start, walkable with no mouse. Verified: `tools/pause_check.sh` (three
sections, with control runs for both halves), `tools/shot_check.sh` A/B against
`v0.13.0`, `tools/match_check.sh`, `tools/split_check.sh`, 512 gdUnit4 cases and
two pictures from `PAUSE=1 tools/screenshot.sh`.

**A solo match genuinely stops; a match with other people in it does not**
- The branch is `NetClock.is_solo()` - peers, not `is_server`, because a
  practice host nobody joined is as offline as a session with no socket, and a
  practice host somebody *did* join is not. Offline the tree is paused and the
  match stops dead. Online the menu only covers, and says so in a line: *"Others
  are riding. You can still be shot."*
- The alternative was worse in both directions. Freezing online stops three
  other people's pass; not saying anything online leaves a player who believes
  the game is paused riding on with their hands off the controls.

**The freeze is a clock realignment, and that is the whole risk in this change**
- `get_tree().paused` stops netfox emitting ticks, which stops every rider,
  phase and timer - the same property M9's handover freeze relies on. The danger
  is not the stopping, it is the starting. netfox recovers from a pause by
  reading its tick back off `NetworkTimeSynchronizer`, whose clock is
  `Time.get_unix_time_from_system()` plus an offset. **Wall clock, which does
  not stop for a pause.**
- Left alone, a three second pause snaps the counter forward 180 ticks *without
  running them*. Every condition in this simulation is dated by the tick it
  landed on and `RoundFlow` is a timeline of scheduled ticks, so the phase would
  have jumped most of a pass ahead while the riders stood on the start line -
  M9's tick-rebase problem arriving from the other direction, and silent until
  something desynced.
- So `NetClock.thaw()` sets **both** clocks back to the frozen tick and stands
  netfox's own recovery down, which is precisely what `NetworkTime.start()` does
  on the way in. The tree is unpaused first, because that is when netfox latches
  the notification; overruling it afterwards makes this deterministic rather
  than a race with the length of one frame.
- `tools/pause_check.sh` section 1 is the proof and the alarm. With the
  realignment taken out it reports *"the tick counter moved 181 after the thaw
  while 0 tick(s) ran"* - the bug, by name. It is the only check in `tools/` that
  makes a claim about an addon's internals, so it is the one to watch after a
  netfox bump.

**Swallowing the event does nothing, because per-player input is polled**
- `InputDevice` reads `Input.is_physical_key_pressed` and friends directly -
  that is the whole reason the class exists (M6) - so
  `set_input_as_handled()` cannot reach riding, firing, readiness, the seat keys
  or the killcam skip, and a d-pad walking the menu would steer the horse at the
  same time. The gate is `InputDevice.suspended`, fanned out over every device
  at the machine.
- It sits in **`raw_strength`**, not `strength`: `vector()` reads the raw
  reading directly, so a gate one level up would have left the aim stick live
  under the menu.
- **The poll still records the hands, not zeroes.** Shifting zeroes into
  `_was`/`_now` would make the first poll after a resume an edge - one shot
  nobody asked for, every time a player closed the menu with the trigger down.
  So `_process` reads past the gate and `just_pressed` is gated instead, which
  refuses a press made *during* the pause and reports nothing for one held right
  through it. With the gate removed, the check reports a shot and a trigger edge
  under an open menu and the horse still driving.

**Four settings, and one of them had to be shown not to move the bullets**
- Mouse aim, stick aim, volume and hip field of view, in `user://settings.json`
  - written through a temporary, parsed back, kept as a backup and set aside
  rather than lost, which is `LocalProgressionStore`'s dance rather than a
  second one invented beside it.
- The field of view is an **optional argument** on `RifleTuning.fov_for` and
  `aim_scale_for`, never a write: `rifle.tres` is a shared `Resource` that both
  ends resolve a shot against, and a build that wrote an override into it would
  retune the game for everybody on the machine with nothing to say so. Both
  callers are client-side, and `fov_scoped` falls out of the arithmetic
  unchanged at full blend - **the zoom is the mechanic, so it stays locked** at
  60 degrees of hip and at 110.
- Touching the camera FOV path is exactly the cosmetic-looking change that moved
  the bullets once, so `tools/shot_check.sh` was run on both sides of it: every
  `SHOT` field is byte-identical to `v0.13.0` - 6 fired, 12 resolved, 11 found a
  rider, 290.6 m to 480.5 m, zero divergences.
- Applied in `PlayerView.bind()` and not only in `setup()`, because that node is
  rebuilt every time a chair changes hands: a sensitivity applied once would
  have quietly stopped taking at the next seat change.

**Three smaller decisions**
- **Start comes off `match_ready`.** It was bound to the pad's Start *and* its
  A, and the menu swallows its own opening press - so a pad on the line would
  have pressed Start, got a menu, and never readied. A still readies, and so
  does anything at all while exactly one chair is waiting.
- **One menu for the machine**, whichever of a splitscreen pair opens it,
  matching how the arena already treats leaving, the round reset and adding a
  bot. There is one window; two menus over it would be two people arguing about
  one screen.
- **The overlay caption**, which the version number does not update for itself.
  It still read "unscope to cycle the bolt" beside a 0.13.x build. See `99618fa`.

**Not done here**: key rebinding, and per-player settings in splitscreen. One
mouse exists and it belongs to whoever claimed it, so one sensitivity is enough
for now. **The Deck number is still owed.**

## 0.13.0 - the ground is generated, and nothing is downloaded (2026-11-11)

M12 generated the combatants and left the arena wearing Kenney's Castle Kit.
M13 takes the ground: the same `tools/gen_art.gd` now writes twelve props as
well as seven figure parts, `ArenaDressing` instances them at the placement
numbers it already used, the armory previews the real horse and the real rifle,
and the three CC0 packs are deleted rather than merely unloaded. Verified:
`tools/ground_check.sh` (six sections), `tools/forge_check.sh` unchanged in what
it measures, and eleven views from `tools/ground_shots.sh`.

**The ground is answerable to the placement numbers, the way a figure is
answerable to the hit volumes**
- A prop stops nothing, so `tools/pageant_report.gd`'s four thresholds have
  nothing to say about a tree. What a prop can get wrong is its **size**: the
  dressing lays fence panels a metre apart, stacks tower courses every 1.6 m and
  flies a pennant off a 2.2 m post, and each of those numbers was written
  against a downloaded model of a particular size.
- So `DressingSpec.EXTENTS` declares the box each prop must fit in and the
  generator measures what it built against it, failing the run both ways. Over
  the box is a fence that overlaps itself for 700 m. Under it - the half nobody
  would ever have noticed - is a gap between every panel.
- **Every prop is instanced at 1.0**, asserted over every transform in every
  chunk. That is the ground's `scale_horse=1.0000`: the authored sizes and the
  placement numbers are now one set of numbers. The only scales left are the
  layout's own `tilt_height` / `tilt_thickness` on a unit lists panel, so moving
  the tilt in the resource still moves the stone, and the seeded 0.8-1.3 jitter
  that keeps a wood from looking stamped.

**"Lane colour is the only saturated thing on screen" is now a measurement**
- It is a claim about every colour table at once, so it cannot live in a comment
  beside one of them. `tests/client/dressing_palette_test.gd` reads the prop
  palette, `ArenaBuilder.COLOURS`, and the sky and fog - which moved out of
  `_build_lighting` into constants so it could - and holds the ground under
  **0.35** of saturation, the sky under 0.45, with both lane colours required to
  clear **0.60**.
- It asserts the **gap** as well, because two tables that each pass their own
  ceiling could still sit a hundredth apart, at which point every test is green
  and the claim is false.
- Saturation rather than brightness: the turf and the stone may be light or
  dark, and what finds a 20 px rider at 400 m is hue. Exempt, and said so: lane
  colour, which is the thing that is meant to be saturated, and the practice
  dummies, which are targets in a training mode rather than scenery.

**Pavilions, which is the one thing M13 adds rather than replaces**
- Four tents behind the start lines, outside the rail and inside the tower ring,
  so the end of a 700 m lane reads as somewhere a tournament is being held
  rather than as where the ground stops. Nothing new in the corridor a rider
  actually looks down.
- The seeded wood had to be kept out of them by **rejection**, because the
  scenery is scattered exactly where the tents now stand - otherwise a large
  tree grows through a tent roof, in the same place on every peer, for ever. A
  rejection is still a function of the same seed, so every peer rejects the same
  placements and the arena stays identical everywhere.
- A pennant is painted the colour of the lane it marks, which is the only
  information the scenery carries. It cannot compete with a rider's banner: the
  dressing fades out at 340 m, well inside the fog.

**Two bugs a check could not have found, and the pictures did**
- **An unpainted horse drew white.** `MountArt.paint(null)` meant "the model's
  own colouring" - which an imported mesh has and a generated one does not, since
  `tools/gen_art.gd` bakes geometry and no materials at all. Two ordinary paths
  pass null: the second or so between a mount spawning and the loadout table
  being published, and `Loadout.BARE`, which is a player choosing "no paint" in
  the armory. Null now means the hide. Shipped at M12, invisible to every check,
  because the fit report measures where geometry is and the forge report always
  had a camo in hand.
- **A doorway or an arrow slit standing proud of a wall was wound against the
  cull and was not drawn at all.** Every other shape the generator builds is
  closed, so whichever faces the engine keeps the silhouette is identical and
  only the shading tells - and the shading of a flat grey box tells you nothing.
  A single flat quad has no such cover. The slits were in the mesh, in the right
  place, with normals pointing out of the wall, and nothing on screen; what
  proved it was re-rendering that surface with culling disabled. The fix is the
  one the banner always had - emit the quad twice, wound opposite ways - which
  is why a banner has always been visible from both sides.
- `tools/ground_shots.sh` exists because of these two. Eleven fixed views of the
  real arena under its own sun and fog: the lane from the start line, mid-pass,
  the crossing, the lists, the rails, a tower, a tent, the wood, the end of the
  lane, and the banner head-on and side-on.

**The banner, the preview and the packs**
- The banner is **two crossed panels**. docs/DESIGN.md makes it the thing a
  rider is spotted by at 500 m unscoped, and the plate it replaces is thin
  across X - broadside from beside the horse, a bright line from in front of it,
  which is where an opponent always is. Twelve triangles buys cloth on every
  bearing. It hangs from the foot M11 fitted by screenshot, unchanged, because
  `--greybox` still A/Bs against that plate.
- The **armory preview instances `MountArt` and `KitArt`** instead of rebuilding
  four primitives. Those need no simulation, so none of the old objection
  applies - and it fixes what the preview is for, since M12 made the camo scales
  tiles per unit of the figure's own object space while the preview was still
  showing them on a capsule. The primitives stay as the `--greybox` fallback.
- `resources/art/horse/`, `knight/`, `castle/` and `licenses/` are **deleted**,
  along with `scripts/client/bone_pose.gd`, which had had no callers since M12.
  `ArtLibrary` loses `instance()`, `mesh()`, `skeleton_under()` and
  `player_under()`: every one of them existed to cope with a file this project
  did not write. `ATTRIBUTION.md` now says nothing in this build is downloaded
  and the check fails the build if that stops being true.
- The whole dressing is **85,632 triangles in 49 draw calls** over 700 m, of
  which a frame sees a few chunks. The Deck number is still owed.

## 0.12.1 — the bolt is worked unscoped (2026-11-11)

The player had no reason ever to leave the scope: the bolt cycled while the
rifle was still up, so the scope went up once at the start of a pass and stayed
up. That deleted the half of the quickscope loop the game is named for. Now a
shot leaves a spent chamber, the cycle runs only with the rifle down, and the
scope cannot come back up until the bolt is home. Verified: full
`tools/run_tests.sh`, and `tools/shot_check.sh` A/B'd three runs either side of
the rule.

**The three rules, and the two that fell out of them**
- Firing does **not** unscope you, and there is no scope blur. Coming off the
  glass is a decision the player makes, which is the point: a missed shot costs
  a scope-out, 900 ms unscoped with no magnification, and a fresh scope-in.
- Scoping back in is **blocked for the whole cycle** — the input is ignored, not
  queued. A held button therefore brings the sight up the tick the block lifts,
  on a fresh snap window. That is not a loophole: the unscoped cycle is paid in
  full either way, and requiring a fresh press would have cost a replicated
  latch to buy a worse feel.
- The cycle starts **automatically on unscope**. No reload input was added.
- A one-tick tap-release shortcuts nothing: the release commits the cycle and
  the gate immediately forbids the re-scope. Pinned by a test, because the whole
  derivation rests on it.
- A no-scope is unchanged. Fired from the hip, the cycle runs from the fire tick
  exactly as it always did.

**The bolt is still never sent, and this is the one thing worth reading twice**
- Making the cycle start at the unscope looks like it must put the bolt on the
  wire: it now depends on input over time, and a latch for "this rifle has been
  worked" is precisely the derived-but-unreplicated variable that was M3's worst
  bug.
- It needs neither, because **the block is the proof**. Scoping back in is
  impossible for the whole cycle, so a scope that came up after the shot could
  only have come up once the bolt was home. The question collapses to one
  integer comparison against `Rider.scope_up_tick` / `scope_down_tick` — the
  same fact as `scope_time`, in the unit a fire tick can be compared against,
  and replicated for the accuracy curve's sake already. Two ints a seat a frame,
  and nothing about the bolt itself on the wire.
- The gate in `Rider._advance_scope` and `Rifle.cycle_start` are **one rule read
  from two places**, which is load-bearing rather than tidy: soften the gate and
  the predicate becomes wrong, not merely generous. Said so at both sites.
- **What it buys is the late message.** The pair is bookkeeping about the scope,
  not the shot, so it is recorded whether or not a peer knows a shot happened. A
  client fires at 1000 scoped since 990 and releases at 1005; the host learns at
  1030 having already simulated 1005–1030 from that client's own input, so it
  holds `up=990, down=1005` and derives the bolt home at **1059** — the
  shooter's own answer, no resimulation, no latency charged. A replicated latch
  would have started the cycle at 1030 and billed the shooter 400 ms it never
  spent. There is a test for exactly this.
- The host asks with **live values and no bound**: a pair newer than the fire
  tick can only forgive, since `up` passes the shot only via a re-scope the gate
  allowed, and older reaches the same answer by `cycle_start`'s third branch.
- The one impurity is that the gate reads `last_shot_tick`, which is not
  rollback state. Blast radius is two peers, the failure direction is
  shooter-favouring and self-healing, and it is written down in docs/DESIGN.md
  next to the 230-tick story rather than left to be discovered.
- `MatchState` is format 7; the rest sentinels are negative, so `rebase` passes
  them through untouched.

**Every harness was already mis-sized for this, not just shot_check**
- Seven rode `80/62/75`, an unscoped run of 62 ticks against a **65-tick wounded
  bolt**. A wounded carrier's cycle would not have finished, the gate would have
  bitten, the scope-in would have shortened from 11 ticks to 8, the cone would
  have opened to ~1.6°, and wounded riders would have started missing — quietly
  stalling every check that needs kills to make progress. `90/62/75` had the
  same hole.
- One schedule everywhere now: `CYCLE_TICKS 90 / SCOPE_AT 70 / FIRE_AT 85 /
  LANE_B_OFFSET 43`. 70 unscoped ticks, bolt home at 56 clear and 67 wounded,
  both before the scope goes back up at 72.
- It also fixed a comment two harnesses had carried for milestones: they claimed
  13 ticks of scope-in and delivered **11**, having forgotten netfox's two-tick
  input delay. `85 − (70 + 2)` really is 13, so the claim is now true and the
  shot lands in the middle of the 180–280 ms window instead of 3 ms inside its
  edge.
- Landed as its own commit *before* the rule, and the full suite run on it, so
  the A/B isolated one variable.

**The A/B, because a cosmetic-looking change has moved the bullets here before**
- Three `shot_check` runs either side at 80 ms / 5% loss, same seed. Client
  shots fired 9/10/9 before against 10/9/9 after; rider hits 14/16/15 before
  against 15/15/15 after; hit ranges 188.1–480.0 m before against 188.1–480.2 m
  after. Fully overlapping distributions — the first baseline sample was simply
  the low end of its own spread, which one sample could not have told us.
- `outside_window`, `bolt_blocked`, `shot_rejections` and `scope_mismatch` were
  **zero in all six runs**.
- The bot tiers were A/B'd the same way, which is what caught the metric fault
  below. Worth doing separately: the tier runs are seeded and deterministic, so
  three `shot_check` samples a side were needed to see past its jitter, while
  one tier run a side was conclusive.

**Saying it, because nobody would guess the rule**
- The HUD's bolt label reads `UNSCOPE` while the chamber is spent and the scope
  is still up, then `BOLT` while it cycles. Order matters: `bolt_remaining` is 0
  in the first state, because the cycle has not started — the rifle is waiting
  on the player, not on itself. `UNSCOPE` names the action, where a word like
  `SPENT` would name a state nobody can act on.
- The bolt cue moves off its fixed 0.34 s delay after the shot, which was the
  wrong moment twice over. The cycle starts when the carrier comes off the
  scope, and **the round going home has to be audible** because the cycle runs
  while the player is unscoped watching the field — put the scope up early and
  you find out the slow way. Both are transitions in replicated state now,
  watched the same way the hoofbeats are, so no new sounds were generated and
  `tools/gen_audio.py` is untouched.
- A trigger pull on a spent chamber with the scope up **clicks dry**. The one
  refusal worth hearing: mid-cycle the player is unscoped and can already hear
  the bolt, so a click there would be noise. Lane-guarded, because a bot's
  machine is the host and without the guard the host clicks for a knight 300 m
  down the lane — the same trap `_on_shot_fired` already carried a comment
  about.
- The trigger buffer needed no new guard. The plan called for one on the theory
  that a pull latched mid-cycle would fire a 6° hip shot when the bolt cleared,
  but `FIRE_BUFFER_TICKS` is 6 and the cycle is 54+, so the latch always expires
  first and the hazard cannot occur. What was added is dropping the latch on a
  spent-and-scoped refusal, which is what makes the dry click one per press
  rather than six.

**The bots needed no code, but they did break a check — and it was the check**
- `_would_take_the_shot` gates on the same `MatchSim.can_fire`, so a bot whose
  bolt is cycling takes the else branch — `_release()`, scope down — and the
  cycle starts out of the cover behaviour it was already running. `maybe_fire`
  has dropped the scope the tick it fires since M7. So no bot logic changed;
  comments only, including one that had become actively wrong about holding the
  scope up to wait a bolt out.
- **What did change is that the rule made every tier better, which failed
  `bot_check`'s "harder is harder".** Measured either side of the rule, same
  seed, 5400 ticks against a passive target:

  | tier | before | after |
  |---|---|---|
  | squire | 30 shots, 3 hits, 1 kill | 28 shots, 8 hits, 2 kills |
  | knight | 51 shots, 8 hits, 3 kills | 27 shots, 23 hits, 9 kills |
  | champion | 19 shots, 9 hits, 9 kills | 13 shots, 9 hits, 9 kills |

- The knight was **spraying**: 51 pulls for 8 hits, which it could afford while
  the bolt cycled under a scope that never had to come down. Requiring the
  unscope took the cheap shots away and its hit rate went 0.157 to 0.852, which
  overtook the champion's 0.692 and tripped the assertion.
- **The champion had not got worse.** 13 pulls, every one inside the snap
  window, 9 hits, all 9 of them head shots, all 9 of them kills — against the
  knight needing 27 pulls for the same 9 kills. `hits/shots` ranked them
  backwards because it charges the champion for aiming at a head instead of a
  torso, and it only ordered correctly before because the knight's spray was
  dragging its own rate down.
- So the metric moved, not the bots and not the threshold: the tier ordering is
  now asserted on **kills a shot**, which is the difficulty claim stated as what
  it means — how dangerous is this tier every time it pulls — and cannot be
  gamed by picking a bigger target. It orders strictly on both sides of the
  rule: 0.033 / 0.059 / 0.474 before, 0.071 / 0.333 / 0.692 after. Hit rate, the
  zones and the window are still printed, because they are what says *why* a
  tier moved. Kills alone could not do the job: they cap on how many rounds fit
  in a run, and both top tiers reach that cap at 9.
- Recorded because changing a failing assertion is the suspicious move, and the
  reason it is the right one here is that the rule did not break the bots — it
  removed the noise that had been hiding a bad measure.

**Found while writing it**
- `Rifle.cycle_start` returned a real tick at rest rather than `NEVER`: with no
  shot fired, the sentinel pair falls through to the third branch and names a
  cycle that finished a million ticks ago. True and harmless — `bolt_remaining`
  clamps to 0 — but not what the function claimed to return, so it now asks
  outright.

## 0.12.0 — M12: the combatants are generated, not downloaded (2026-11-11)

`tools/gen_art.gd` builds a faceted horse and rider from the constants in
`scripts/sim/hitboxes.gd`. No skeletons, no downloaded figure, and the gait is a
function of ground covered. Verified: `tools/forge_check.sh`, five sections.

**The art is answerable to the hit volumes, so it is built from them**
- M11 bought CC0 models and spent the milestone trimming somebody else's
  proportions back to this repo's numbers: scaling by height, turning the model
  to face the lane, shifting it 3 cm to centre it in its own volume, then
  overriding the neck bone every frame because the drawn head stood 26 cm clear
  of anything solid. That proved the fit discipline works. It also showed the
  trimming *was* the art pass.
- Authored at 1:1 in `Hitboxes`' own metres, so `HORSE_SCALE` and
  `KNIGHT_SCALE` are both `1.0`. A report reading `scale_horse=1.0000` is the
  one-line proof that no fitting happens any more.
- The skull lands on `HEAD_CENTRE` at **0.0 cm** and both hands on their arm
  capsules at **0.0 cm**, against 3.1 cm at M11 — not because the solve got
  better but because there is no solve: the arm is built along
  `Hitboxes.ARMS`, so it cannot be anywhere else. M11 had to measure the drawn
  skull and feed the offset back into a constant; that constant is gone.
- Worst excursion **8.4 cm** on the horse and **5.1 cm** on the rider, against
  M11's 8.4 cm, under the same 10 cm threshold and the same instrument.

**`.tres`, not `.res`, and this is the one place M12 departs from the plan**
- docs/DESIGN.md said binary. Binary cannot be reproduced: Godot's binary writer
  mints a random five-character `scene_unique_id` for every resource in a file,
  so the same `ArrayMesh` saved twice gives two files of **identical length**
  differing in exactly five bytes — `local://ArrayMesh_kh6jk` against
  `local://ArrayMesh_eagbx`.
- That id cannot be pinned from script. Assigning `scene_unique_id` is rejected
  outright on an `ArrayMesh`, and on a material 4.7.2 silently swallows it as a
  Godot 3.x `SpatialMaterial` remap. Dropping the embedded materials removed
  four of the five differences and left the mesh's own id, which nothing can
  reach.
- The text writer has no internal-resource table for a single resource, so it
  mints nothing. Measured, not assumed: 7 of 7 models regenerate byte for byte.
- Both halves are load-bearing. Saving to `.res` breaks the regeneration
  section; embedding a material breaks it again by a different route. Neither
  looks like a mistake at the call site, so the reason is written at the top of
  `tools/gen_art.gd` as well as here.
- The colours moved to `FigureSpec` as a consequence, which is where they
  belonged: a flat colour in a constant is readable and diffable, and the same
  colour inside a committed binary is neither.

**M11 was drawing a greybox capsule inside every rider**
- `RiderView._ready` hid the primitive the moment the art came up, and
  `_process` set `_body.visible = occupied` every frame afterwards and put it
  straight back. So a 3,456-triangle capsule was drawn inside each occupied
  chair, invisible because the knight was over it.
- **6,912 triangles a mount** — two thirds of the 10,400 the M11 art pass was
  measured at, and the reason M12's 7,000 budget looked unreachable. A dressed
  mount now draws **2,678**.
- Fixed as `occupied and _art == null`, which is exactly what the greybox is
  for: `--greybox` and a machine with no window both leave it null and both
  want the primitive.
- **What this does to M11's perf numbers, precisely.** M11 recorded that a
  `CapsuleMesh` at Godot's defaults is 3,456 triangles and that a dressed mount
  came to "about 10,400" — both true, and the second only because the first was
  being drawn twice over inside the art. So the 10,400 described a bug rather
  than the cost of the art pass, and DESIGN.md's perf row is corrected to say
  so.
- The **A/B direction still stands**, and it is worth being exact about why
  rather than discarding the number. `--greybox` and the art arm are two
  configurations the game really shipped, so 0.17 ms at one viewport is an
  honest difference between them. What it is not is the marginal cost of the
  art: the art arm was carrying 6,912 triangles of hidden primitive that the
  greybox arm did not need to be rid of, so the figure overstates what the
  models cost. The Deck run owes a fresh A/B either way, and now it will be
  measuring the right two things.

**No skeletons; the gait is a function of distance**
- M11 played a baked gallop and scaled its rate by speed. A clip is honest at
  exactly one speed — M11's was 7.2 m/s and the game rides from 8 to 18 — so the
  hooves skated at both ends and the rate had to be eased to hide the cut.
- The stride phase is now `Mount.distance` over a 6 m stride, so a hoof cannot
  skate at any speed and nothing is sent or stored: a peer that disagreed about
  the distance would already be wrong about the match.
- Ten instances to an animal rather than one skinned mesh with a skeleton
  ticking behind it. What moves decides what is a part: the barrel and tail do
  not bend, the neck nods, the legs swing and flex.

**The second is drawn crouched, and only the torso may crouch**
- M5 called the second "a spotter crouched forward over the withers", and until
  now that posture existed only in `SEAT_OFFSETS` — the same upright figure,
  moved. It has its own hunched body and its own leg placement.
- The hunch stops at the shoulders because it has to. A seat's volumes are one
  body translated, so the second's head is still a sphere at `HEAD_CENTRE` in
  its own frame; pitching the whole figure 12 degrees carries the helm 24 cm off
  that sphere, 27 cm outside it once the helm's radius is counted, against a
  10 cm budget. The head stays on the volume people shoot at and the neck
  bridges the gap.
- The horse does not move with the seat either. In the second's frame the barrel
  is 0.50 m higher and 0.70 m further back, so the primary's boot placement
  lands 11.9 cm outside it, hanging in front of the horse's chest. A crouched
  jockey has its knees up anyway.
- `tools/pageant_report.gd` measures the second now. It did not before, because
  there was nothing to measure: the same geometry against the same volumes
  reports a number that cannot fail.

**The camo did not need re-tuning, and docs/DESIGN.md predicted that it would**
- The plan warned that authoring at 1:1 would re-tune `resources/camos/horse_*`
  "or the pattern comes out three times too fine". It came out right untouched,
  and the sign was the other way round.
- `pattern_scale` is tiles per unit of *object* space. The greybox was authored
  in metres, so M8 tuned those numbers against metres; M11's horse carried a
  6.905-unit object space, which multiplied the pattern by 3.24 without anybody
  re-tuning anything. Authoring at 1:1 returns the pattern to the scale it was
  chosen at. No camo definition changed.
- The pattern is also continuous across the withers, which it was not on the
  greybox and which is not because the figure is one mesh — it is nine. The body
  and the neck are authored in mount-local metres with the hinge cancelled in
  the node above the mesh, so they share an object space. The legs are the
  deliberate exception: one mesh stands at four hips, so it is hinge-local and
  the pattern restarts where nobody can see it.

**Three bugs the work turned up**
- `pageant_report.gd` read `ARRAY_INDEX` into a typed `PackedInt32Array`. A
  non-indexed surface has no index array and Godot returns **null**, not empty —
  flat shading cannot share a vertex between faces, so there is nothing to
  index. The assignment threw and killed the function silently: the triangle
  count simply stopped being printed while the run still reported
  `problems=0`. `forge_check.sh` now fails when the count is absent, because an
  absent number and a passing one look identical in a log.
- A node name cannot contain a dot, and Godot sanitises it without saying so.
  The joint markers are named for M11's bones — `Palm.R`, `Palm.L` — so they
  were created under one name and looked up by another, and every hand read as
  the origin: 208.6 cm off, which is a rider's hand to its own feet.
- `tools/godot.sh` could exec itself forever. Every check sets
  `GODOT="$ROOT/tools/godot.sh"`, which is right, until someone also *exports*
  `GODOT` to find the pinned binary — which is what a git worktree needs, since
  `.tools/` is not in one. Bash keeps an already-exported name exported when a
  script assigns to it, so the wrapper was handed its own path. What it looks
  like is four sections of a check failing in a row with empty logs. Guarded.

**The rifle keeps its rail and bipod out of the glass**
- Both are placed by one rule: the scoped camera stands at the rifle mount's
  origin with a 14 degree field, so anything in front of it inside 7 degrees is
  drawn across the sight picture. The rail stops at `z = -0.22` because a
  centimetre further forward lays a bar across the bottom of every scoped frame;
  the folded bipod lies under the fore-end, the one place far enough below the
  sight line to be free of the rule.
- The rifle and the plate stay runtime primitives rather than baked. They are a
  few hundred triangles of boxes and tubes, and a baked mesh buys them nothing.

**Checks**
- `tools/forge_check.sh`: the models regenerate byte for byte; nothing on either
  figure stands more than 10 cm outside something solid; every part the build
  names loads; surface 0 takes the camo and nothing above it does, read back off
  a real mount through `MountView.paint`; a dressed mount is under 7,000
  triangles; and no script names a downloaded figure pack.
- `tools/forge_shots.sh` is new and is the half a harness cannot do. It stands
  the mount still and walks a camera around it, because `screenshot.sh` only
  ever shoots from behind the player's own shoulder and cannot frame an animal.
  It earned itself at once: every section above passed on a first draft that
  read as a cow, with a straight pole for a neck and four table legs. The
  arched crest, the early leg taper and the rounded croup came from the picture,
  not the numbers.
- The Quaternius horse and knight stay on disk, unloaded by anything, until M13
  removes the dressing packs with them.
- **The Deck number is still owed**, now for the fifth milestone running.

## 0.11.2 — the game can be started, fired and aimed (2026-11-11)

Three faults reported from the shipped `export/linux` build: the ENTER prompt
did nothing, the left mouse button did not shoot, and the unscoped reticle did
not agree with where scoping in would land. The first two were one bug.

**`InputDevice.just_pressed` could never return true**
- `_process` polled at priority -200 - ahead of every reader, as its own comment
  intended - and wrote *this* frame's reading into the slot the comparison
  treats as last frame's. So the comparison was a value against itself, and
  every edge-read action was dead: `match_ready` (Enter), `fire` (LMB),
  `killcam_skip`, `seat_1`-`seat_4`, `seat_cycle` and `local_join`.
- Riding and scoping were unaffected because they are level-read
  (`pressed`/`axis`/`vector`), which is why the report was "LMB doesn't shoot"
  rather than "nothing works".
- `R` worked because `ride_reset` is event-driven in
  `TournamentGrounds._unhandled_input` and never touches a device - and because
  `restart_round` calls `_form_round` unconditionally, with no phase check and
  no readiness gate. It started rounds nobody had readied.
- Fixed by shifting a two-slot history (`_now` -> `_was`) rather than
  overwriting one. The poll keeps its priority: correctness no longer depends on
  where it runs, so a reader added at any priority cannot break a key again.
  Asking before the poll costs a frame of latency and never an edge.
- The poll stays *unconditional*, which is what keeps the click that recaptures
  a released cursor from arriving as a shot on the next frame.

**Ready on any key, when there is only one chair it could mean**
- The named key still works and is still what a splitscreen pair is told to
  press. Underneath it, any key, pad button or mouse button now readies the one
  local chair that is waiting - `MatchSim.sole_awaiting_slot`. With two chairs
  waiting the press cannot be routed, so the prompt goes back to naming a key.
- A mouse click counts only once the cursor is already captured, because while
  it is visible the click's job is to take it back.
- The prompt reads `ANY KEY — READY` when that floor is live, `ENTER — READY`
  when it is not. It had promised one key that happened to be the only one that
  could not work.
- This also clears a second deadlock: `restart_match` resets readiness and
  re-gates through `_try_start`, so after a solo match was won even `R` was a
  no-op, waiting on an Enter that could never arrive.

**The reticle now marks where the round goes**
- There was no hip crosshair at all. The only unscoped mark was the cone ring,
  drawn at the middle of the screen - and riding, the camera is an orbit 7.8 m
  behind and outboard of the sight, looking **25.8 degrees** away from the shot
  line. The one aiming cue the game drew pointed at nothing.
- Worse inside the snap window, which is the half that matters: the FOV
  interpolates in magnification but the rotation blend was linear, so at
  180 ms of a 260 ms scope-in (blend 0.692) the camera sat at the sight and
  still pointed **7.9 degrees** off the shot line, in an 18.8-degree field.
  That put the true shot line near the rim of the glass for every quickscope in
  the game.
- `CameraRig.basis_lead = 1.6` now leads the rotation exactly as
  `position_lead` already led the position, so the view is on the shot line by
  blend 0.625 - before the window opens. The claim at the top of `camera_rig.gd`
  is now true of every shot worth taking rather than only of a held scope.
- `CameraRig.aim_uv` projects the shot line to screen, and
  `scope_overlay.gdshader` takes it as `centre`: the reticle, the cone ring and
  the hit marker hang off the aim point, while the glass stays on the middle of
  the screen because the tube is in front of the eye. At full zoom the two
  coincide.
- A short cross and pip are drawn at the hip inside the cone ring, cross-faded
  against the scoped reticle. The ring is kept: the aim point is now exact and
  the 6-degree scatter around it is not, so a centred hip shot that misses reads
  as the cone rather than as another bug.
- Built from the same terms as the ray, sway included, and deliberately without
  `cone_deviation` - per-shot scatter belongs in the ring, never in the mark.

**A latent origin double-count, found on the way**
- The shooter's own prediction composed `Rider.sight_offset_at` against
  `Rider.pose_at`, and both carry the seat offset - so it started the round from
  a point the host would never derive. The host composes against the bare sample
  pose, and so does the camera; the prediction was the odd one out.
- Latent only because a primary's seat offset is `Vector3.ZERO` and a second
  does not carry the rifle. A reseated survivor would have made it a live origin
  mismatch, which is the guard `shot_check` already watches.

**Free ammunition is now a rule**
- `MatchRules.free_ammunition`, a lobby checkbox, and `--free-ammo[=on|off]`.
  Off by default: the default supply already hands over three rounds a pass.
- Read alongside `MatchSim.unlimited_ammo` rather than assigned into it, so the
  rules arriving over the wire cannot overwrite what a harness set, and a
  harness cannot leak into a match that never asked.

**Verified**
- `tests/client/input_edge_test.gd` presses real keys and buttons:
  `Input.parse_input_event` moves the state `InputDevice` reads, so the whole
  path from event to edge is exercised rather than mocked. A press is reported
  exactly once, a held key does not repeat, a press the reader missed does not
  arrive late, and the answer does not change within a frame.
- **That test was run against the pre-fix code and fails on it**, which is the
  only reason to believe it. Eleven milestones of checks missed this bug because
  every one of them calls `MatchSim.set_local_ready` or `MatchSim.fire` directly,
  and the old unit test asserted only that the *first* question about an edge is
  false - the one case the broken code got right.
- Every action bound in `project.godot` is asserted to have a reader in
  `scripts/`, format-built names included, so a binding that reaches nothing
  fails the suite rather than a playtest.
- `tests/sim/second_test.gd` pins the origin composition on a second, the one
  chair where a double-counted seat offset is visible at all.

**Not done**
- The Deck number is still owed.

## 0.11.1 — M12 planned: the art will be generated, not downloaded (2026-11-11)

A design session, not a build. No code changed and no asset moved; what changed
is a locked decision and the two milestones that follow from it.

**The art direction is now faceted low-poly, flat colour, generated from numbers**
- M11'''s CC0 packs are to be replaced rather than revised. The argument is the
  one `kit_art.gd` already makes for the rifle and the plate - a model somebody
  else chose the proportions of has to be trimmed back to `hitboxes.gd` anyway,
  so it is built from it instead.
- This is the shipped look and not a blockout. Hard edges, one flat colour per
  surface, no authored textures, and a dressed mount budgeted under 7,000
  triangles against about 10,400 today.
- `tools/gen_art.gd` bakes every model and commits it as `.res`, on the same
  terms `tools/gen_audio.py`'''s sounds already have: the done-when check
  regenerates the set and diffs the bytes.
- No skeletons. The gait becomes a function of speed, which M11 was two thirds
  of the way to already - the knight was posed by hand with its
  `AnimationPlayer` removed, and the horse'''s head bone was overridden every
  frame after the clip ran. A baked clip is honest at one speed, and this game
  rides from 8 to 18 m/s.
- The camo needs no UVs - `camo.gdshader` is triplanar in object space and said
  so at M8. It needs the surface split paint already selects on, and the horse
  camo scales re-tuned for 1:1 geometry.
- The pageant is played straight and the kit is not: the helm'''s visor is a
  block of pixelated shades.

**Split in two, because a horse is the hard one**
- M12 takes the combatants - generator, horse, rider, gait, the rifle'''s rail and
  bipod, `tools/forge_check.sh`, and the horse and knight deleted.
- M13 takes the ground - trees, rocks, fence, lists, towers, banners, pennants,
  the armory preview, and the Castle Kit deleted, after which
  `ATTRIBUTION.md` says nothing in this build is downloaded.

**Not done, by design**
- Nothing was built. `docs/DESIGN.md` carries the decisions and the two
  milestone rows; the code is M12'''s job.
- The Deck number is still owed, now for the fourth milestone running. M12 is
  the pass most likely to pay it down, since it replaces ~10,400 triangles with
  ~6,000 - but a desktop still cannot answer the question.

## 0.11.0 — M11: the art pass, the sound and the herald (2026-11-10)

The tournament ground has a horse on it, a knight on the horse, a fence down
both sides and a banner over the lists. It makes noise. A herald says what just
happened. None of the simulation changed.

**The art is fitted to the hit volumes, and that is the whole discipline**
- The horse and the knight are Quaternius's, the dressing is Kenney's Castle
  Kit, all CC0 and vendored unmodified - see `ATTRIBUTION.md`. Nothing was
  edited: scale, facing, pose and materials are applied at run time from numbers
  in `ArtLibrary`, `MountArt` and `RiderArt`.
- `hitboxes.gd` has said since M1 that the model and its constants "move
  together or the game lies". So the rider's pose is **solved** rather than
  authored: the upper arm is turned until it points at the far end of its own
  arm capsule, the forearm continues down it, the knee and the boot are aimed
  inside the horse's body capsule, and the figure is slid until its skull sits
  on `HEAD_CENTRE`. Move a constant and the rider follows it.
- `tools/pageant_report.gd` skins every vertex on the CPU into the pose the game
  puts it in - skinning happens on the GPU and there is no read-back - and
  measures it. The skull lands on the head volume **exactly**, the hands 3.1 cm
  off the arm capsules, the plate is the slab that stops a round to the
  millimetre, the barrel ends where a tracer leaves, and nothing on either
  figure stands more than **8.4 cm** outside something solid.
- **The horse's head is tucked down its own neck capsule every frame.** The
  model stands with its head up at 2.14 m; the neck capsule runs from the
  withers down and forward, which is a horse at the charge. Left alone the drawn
  head stood **26 cm** clear of anything solid, at the height a rifle is levelled
  through - a round would have gone through the animal's skull and into the
  chest behind it.
- **Aimed at points, never turned by angles.** Two artists, two armatures: the
  knight's feet are inverse-kinematics targets parented to the root rather than
  to the shins. Conjugating a rotation into the parent bone's basis is the
  textbook way to do this; it worked on the arms and quietly did nothing
  recognisable to the legs, which came out along their parent's own axis
  whatever they were aimed at. `set_bone_global_pose` lets the engine do the
  conversion against the rig that actually exists.
- The legs are drawn and are not solid, because the hit model has no leg volume
  and a horse without legs is not a horse. The figure is measured and printed
  every run rather than left unsaid.
- The rifle and the plate are built from numbers, not downloaded: they are the
  two objects the shot path reads.

**Two things a screenshot found in a second that no amount of reading would**
- The banner hung a clear metre above its own pole: Kenney's cloth runs
  *upward* from its origin and it had been placed by its top edge.
- The scoped view was a black disc with a bright rim - the player looking at the
  back of their own scope. The camera stands at `sight_offset`, which is the
  rifle mount's own origin, so the scope is now a tube *around* it, open at both
  ends, where back-face culling makes it vanish. The barrel then has to come off
  that axis, which is what a telescopic sight is.

**Every sound is written by a script in this repository**
- `tools/gen_audio.py` generates all 23 from the Python standard library and
  nothing else. No recording to licence, credit or remove; each is seeded by its
  own name, so regenerating reproduces the committed bytes, which the check
  verifies. The same call M8 made for the camo patterns.
- **A shot is heard when it arrives, not when it is fired.** At 140 to 500 m
  sound takes 0.4 to 1.5 seconds to cross the lists, so an enemy rifle is a
  round that has already hit you followed by the crack that says where it came
  from. Measured: 491 m arrives 1432 ms later, 70 m arrives 205 ms later, each
  within 2 ms of distance over the speed of sound. Your own rifle is not
  delayed - your ear is at the muzzle.
- Near and far are two recordings rather than a filter. Air does not just dull a
  report over 400 m; it removes the transient and adds a tail the near one never
  had.
- **A bot's rifle was going off at the player's own muzzle**, because
  `shot_fired` fires on the shooter's machine and a bot's machine is the host.
  The cue log is what found it - an audio bug is invisible until the cues are
  written down.
- Hoofbeats are counted off `Mount.distance` rather than off frame delta, so the
  same pass sounds the same on a 60 Hz machine and a 160 Hz one and the harness
  can reproduce its own result.
- Five pan buckets, because Godot pans a voice by its bus. It barely matters in
  a corridor: two riders close down lanes four metres apart, so the enemy is
  within four degrees of dead ahead at any range worth shooting at. The stereo
  field speaks at the crossing, and there is a check run that goes there.

**The herald decides what is worth saying**
- Until now every line was a `Hud.say` beside whatever signal had fired, so two
  landing on the same tick meant the second won - and the second is usually the
  quiet one. A chambering round could wipe out "A KILL". Announcements now carry
  a weight and the loud ones hold the line.
- One herald per player: a splitscreen pair can be on two different teams, and
  "ROUND TO YOU" is a fact about a chair. One horn between them, because two
  heralds blowing the same note a frame apart is a flam rather than a fanfare.
- A kill is named for how it was taken - `QUICKSCOPE · 483 m · FIRST BLOOD`.
  FIRST BLOOD is once a match, and a DOUBLE has to be inside one round: a plain
  tick window called the opening kill of round 2 a double on the closing kill of
  round 1.

**Nothing is loaded on a machine with no window**
- Putting the models into `mount.tscn` would load a skinned mesh, a skeleton and
  six animation tracks inside `MatchSim._spawn_mounts` - on the match-startup
  path, in every headless harness in `tests/net/`. M8 learned what that costs.
  A headless peer draws nothing, so it loads nothing, and every net check keeps
  the timing it was verified at.
- `--greybox` makes that a configuration the build can be put into on purpose,
  which is what turns "the art costs 2 ms" into a measurement.

**The Deck pass: a sharper instrument, and a number still owed**
- `--profile` now prints draw calls, primitives and video memory, and
  `tools/perf_check.sh` runs every configuration twice - with the models and
  with `--greybox`.
- Shadows went from four parallel splits over 320 m to two over 180 m, the
  dressing casts none, and every repeated thing in the arena is a `MultiMesh`
  cut into 100 m chunks with a visibility range.
- Baked lightmaps are off the plan, and `docs/DESIGN.md` now says so: the arena
  is generated from `ArenaLayout` at run time, and a bake needs an authored
  scene with a UV2 unwrap. The two decisions are incompatible and the
  data-driven one is load-bearing.
- The **figures** turn out to be far cheaper than the greybox capsules they
  replaced: Godot's `CapsuleMesh` at its defaults is 3,456 triangles and a
  greybox mount is four of them, where the horse is 690 and the knight 956. What
  the art pass actually costs is the arena, in draw calls. Measured at 1280x800
  on an RTX 3080: 0.43 ms to 0.60 ms at one viewport and 0.56 ms to 0.78 ms at
  two, with draw calls going from 105 to 139 and from 136 to 219. All of that is
  inside a frame that never reaches a millisecond - which is another way of
  saying this machine cannot answer the question. **The Deck number is still
  owed**, now for the third milestone running.

**Verified**
- `tools/pageant_check.sh`, five sections: the fit, a champion match, a close
  pass against a squire, a crossing nobody dies in, and the sound files
  regenerating byte for byte. PASS.
- 451 unit tests, 30 of them new: the sound field's delay, level, pan and
  near/far choice; the herald's precedence and what it calls a kill.
- Every M1-M9 check still passes unchanged, which is the point of the
  no-window rule.

**Not done in M11, by design**
- M10's Steam transport, which was skipped rather than dropped: nothing here
  depends on it and the `NetTransport` seam is untouched.
- The Deck measurement itself.
- Spoken herald lines. The horn and the on-screen text carry the register, and a
  synthetic voice over a sincere medieval tone was a gamble not worth taking.

## 0.10.0 — M9: host migration (2026-11-09)

The host can be killed mid-round and the match carries on. Everyone freezes,
agrees who takes over, dials in to them, gets their own horse back, and re-rides
the pass from its line with the same score, the same rounds in the chamber, the
same wounds and the same plates.

**A dead host cannot be asked for anything, which decides the whole shape**
- The host broadcasts a whole `MatchState` to every peer: twice a second, and
  immediately whenever something decisive happens - a wound, a kill, a round, a
  chambered round, a round spent. The cadence alone was not enough, and the check
  proved it twice: a host killed between heartbeats handed its successor a rifle
  with the spent round still in it.
- Sent **reliably**, which it was not at first. A snapshot is a little over 2 KB,
  above ENet's 1392-byte MTU, and an unreliable packet that has to be fragmented
  is dropped *whole* when any one fragment is lost - so at the 5% loss this
  project tests at, a tenth of the heartbeats would have vanished in bursts for
  no saving. ENet said so in as many words the first time it ran.
- The host also publishes an ordered **succession roster** with each peer's
  address and the port it would listen on. A client is connected to the host and
  to nobody else, so when the host goes it cannot ask who else survived: every
  peer walks the same published order from the top and gives up on a candidate
  that does not answer within three seconds. Three peers who cannot see each
  other reach the same answer with no negotiation.
- `MatchState` needed no new fields for any of this. It has been a full snapshot
  since the first commit because `docs/DESIGN.md` said M9 would need one.

**Two things do not survive a migration, and both are identity, not state**
- **A peer id names a session, not a person.** Godot 4.7 hands them out at
  random and a reconnection draws fresh ones, so every id in the seat table names
  nobody the moment the host changes. Chairs are now also keyed by a **token** a
  machine mints for itself and presents again on the way in. A chair whose owner
  is dialling back in is *held*: empty, so a short-handed round rides without it,
  and still named, so its owner gets it back rather than the arena being dealt
  out again. The slot is held with it - a splitscreen pair is one token in two
  chairs and only the slot tells them apart.
- **A tick names a moment in an epoch that has ended.** `NetworkTime.start()`
  sets netfox's counter back to zero, and every condition in this game is
  remembered as the tick it landed on. Restored as it stands, a snapshot's wounds
  all land a thousand ticks in the future, which reads as a pair of unhurt riders
  with whole plates. The successor rebases the whole account by one offset, which
  preserves what each of those ticks is actually asked: how long ago, and in what
  order.

**The pass is re-ridden from its line, and that pays for itself twice**
- A new `PHASE_REFORM` holds the pair on the line of the pass they were riding.
  It is not an armed phase and it is deliberately longer than the 250 ms rewind
  window - because a migrated host inherits an **empty** hitbox history for every
  mount but the one it was riding, the old host's samples having died with it. By
  the time anyone can pull a trigger there is a past to resolve it against.
- It is also the window the survivors dial in through, so the charge is named
  once the match is whole rather than on a timer.
- A ride-out or a turnaround cannot be re-ridden, since neither starts anywhere
  in particular, so a migration during one re-forms on the *next* pass's line.
- The freeze needed no pause flag anywhere in `sim/`: stopping netfox's clock
  stops every rider, phase and timer, because all of them are functions of the
  tick.

**A side with nobody left on it loses the match**
- The short-handed rule says a 2v2 a rider short rides 2v1, which is right. A
  side with *nobody* on it is not short-handed, it is absent - and the round
  decision skipped an empty lane rather than deciding against it. So a 1v1 whose
  only opponent quit would have ridden on for ever: nothing left to kill, no
  result, and no record of the match. It is now awarded to the rider still
  standing, which is also what makes a migrated duel a finished match rather than
  a lap of an empty arena.
- **A side has to be empty for two seconds, not an instant.** A departure is a
  moment and an abandonment is a state. Chairs are legitimately empty for a
  while during a migration - their owners are dialling back in - and the first
  version of this rule, which fired on the disconnect itself, also awarded
  somebody the match when everyone closed their windows at the end of a session.
  M4's check caught it as the match ending twice, once by being played and once
  by everybody going home.

**ENet's defaults made a killed host look like a stalled match**
- A peer is given between 5 and 30 seconds of silence before ENet reports it
  gone. Sensible for a link that might come back, useless for a host that has
  been killed: the match simply stood still. Now about 2 seconds, which survives
  the worst link this project tests at and notices a dead host while the players
  are still looking at the same pass.

**Two faults found by the check rather than by reading**
- A chair dealt out on arrival had **no name on it**. The host seats a peer the
  moment ENet reports the connection, which is before the message carrying that
  peer's token can possibly have arrived - and the request that carries it is
  answered by a function that deliberately leaves an already-seated peer alone.
  So the snapshot named nobody, the survivor could not tell which chair was its
  own, and it handed both horses to nobody. One missing line, and two silent
  failures: an arena where nobody is sitting anywhere also has no empty lane to
  award the match to, so the match did not end either.
- A rejoining peer came back to **three chairs**. The host seats an arriving peer
  the moment ENet reports the connection, which is necessarily before that peer
  has said what it is called - so a player dialling back in was holding a chair
  picked for a stranger as well as the two being kept for it by name. M6's
  splitscreen check found it, because its own teardown migrated a match: the pair
  came back to its own two chairs plus the one it had been handed at the door. A
  reclaiming peer now gives up whatever it was dealt, and nothing is dealt out at
  all while a re-form is pending.
- A session that nothing took over was **never torn down**. netfox kept ticking
  against a closed peer, asking it for its id every tick, which Godot answers
  with an error - for ever. The first run that armed a migration and then
  switched it off wrote 450 MB of the same line into a log before anything else
  went wrong. The session is now suspended on a lost host whatever happens next.

**Nothing is sent when nobody could act on it**
- The heartbeat is skipped when there are no peers, and when the peer has opted
  out of migration. A host playing alone - practice, or a harness driving one
  process - was serializing the whole match twice a second and sending it to an
  empty room.
- That was not only waste. It is 2 KB of reliable traffic a second on a link that
  some of this project's checks measure to the tick, and switching M9 on moved
  M7's bot check by exactly one sample tick in a hundred and seventy before this
  guard existed.

**The older net checks opt out of migration**
- Every check in `tools/` ends with the host closing its session, which is
  indistinguishable from a host that was killed - so with migration armed, the
  survivors re-formed the match among themselves instead of reporting, and then
  compared notes about an arena that had been re-seated underneath them. They now
  say so explicitly rather than relying on timing: M9 is checked where it
  belongs, and the other eight control for it.
- That is not a product behaviour being hidden. A host that quits deliberately
  *should* hand the match on, and does - ENet sends a disconnect notification, so
  the handover starts immediately instead of waiting out the timeout.

**Verified**
`tools/migration_check.sh`, six runs, the host **SIGKILLed** in every one.

- **A duel whose opponent was the host.** Took over in 3 ms; the account matched
  the last snapshot the dead host sent, field for field - score, round, ammunition (the round
  it had just fired was still spent), the horse hit, every plate. Then the match
  was awarded to the rider still standing, and ended.
- **A 2v2 as four processes**, 80 ms / 5% loss. Exactly one of three survivors
  took over, in 3 ms; the other two dialled in and were put back in their own
  chairs in 653 and 654 ms. The re-ridden pass closed 201 m to its crossing with
  five shots resolved by the new host - a shot path running against a rewind
  history it had built from nothing. The two rejoined peers agreed with the new
  host at **154 of 154 sample ticks each** about phase, pass, round and both
  riders' sides, and disagreed at none.
- **A splitscreen pair as the new host**, first in the succession order, came
  back to *both* its chairs, told apart by slot.
- **Two migrations in one match.** The new host was killed in turn. The second
  handover carried the match as faithfully as the first.
- **The same 2v2 at 250 ms** round trip, where dialling, the clock sync and the
  re-form all take appreciably longer: one takeover, two rejoins in 819 and
  820 ms, 154 of 154 ticks compared each, nothing in disagreement, the account
  unchanged.
- **The control arm.** The same kill against `--no-migrate`, required to fail -
  and it does. Without it none of the above tells a handover apart from a client
  that never noticed.

**Not done in M9, by design**
- It does not survive the elected peer dying *during* a handover: the succession
  order is walked once, so that failure is reported rather than recovered.
- It does not work behind NAT. The roster carries the addresses the host
  observed, which is a transport concern - `SteamTransport` (M10) answers the
  same question with a lobby member id instead.
- A peer's token is taken at its word, so a peer on the same LAN could claim a
  chair that is not its own. That is what a real identity buys, and it arrives
  with M10 as well.

## 0.9.0 — M8: progression, camo and the armory (2026-11-09)

Paint, and a record of what you did. Camos go on the horse's hide and the
rifle's barrel, chosen in a new armory screen with a live preview of each, and
everyone in the match sees everyone's. A save file under `user://` remembers it,
along with nine counters kept in two columns: one for matches of people, one for
practice.

**Only an id crosses the wire, because the camos are baked into the build**
- A `Loadout` is two `StringName`s. Every peer has every `CamoDefinition` on
  disk before the match starts, so the host collects one loadout per peer as it
  seats it and republishes the whole table on the same cadence as the seat
  mapping and the rules - whole rather than as a delta, so a late joiner needs no
  catch-up path.
- Nothing cosmetic enters `sim/` and the rewind has never heard of it. A camo is
  never a hitbox, so a loadout arriving late, early or not at all cannot change
  who got shot.
- Every id is resolved against the library at **both** ends, not just the
  host's. Two builds with different camo lists would otherwise leave a client
  looking up an id it has never heard of.
- Nothing off the wire is trusted: the array is clamped to the chairs a machine
  could hold, and a peer sending `{"horse": []}` was a crash until a unit test
  found it - `String()` has no constructor for an `Array`, so one peer could have
  stopped another by declaring nonsense. Anything that is not a string now reads
  as the empty id.
- A chair wears the starter paint for about three seconds after its owner joins.
  The host seats a peer the moment ENet reports the connection, but that peer
  only declares in `MatchSim.begin`, which runs after netfox's clock sync. The
  window closes before anybody rides, because a match waits to be readied.

**The shader is triplanar in object space, and that is not interchangeable**
- The greybox primitives have a UV layout that stretches a pattern along the
  capsule caps and breaks it at every box seam. Triplanar needs no UVs, so M11
  can swap in real models without re-authoring anything here.
- Object space rather than world space: a world-space pattern is fixed to the
  arena, so a galloping horse would slide through its own paint.
- The mask value is **quantised** into a palette band, not interpolated. Camo is
  flat shapes of colour; blending them gives tie-dye.
- Patterns are procedural `NoiseTexture2D` inside each `.tres`, so no texture was
  authored or downloaded. The palette is a `vec4[4]` whatever the camo declares -
  a two-colour camo repeats its last - so every camo is one upload and one
  pipeline.
- One material per camo and base colour, shared by every mesh wearing it. Four
  chairs on two horses is four materials, not twelve. Assigning the same instance
  to the hide and the neck is also what makes the paint continuous across the
  joint.

**The banner, the body and the plate never take paint**
- A rider at 500 m is about 20 px tall and the banner is what makes a team
  readable at that range. The body is how you tell whose rider that is, and the
  plate has to be findable at 400 m because baiting it out is the tactic it
  exists for.
- A camo is a silhouette-breaking device by definition, which is realistic and
  exactly wrong here. Palettes are held to 0.35 of luminance spread, checked by a
  unit test over every shipped camo.
- This is the half of the done-when that needed a check rather than eyes: a camo
  that leaked onto the heraldry would look fine in a screenshot. The check reads
  it back off the meshes, and it was confirmed to fail when the banner was
  deliberately painted.
- The pair share one animal, so the **primary's** horse camo wins: it carries the
  rifle at the start of a round, it is the chair the killcam frames, and it is
  the only one that exists in a 1v1. The rifle is painted per chair instead,
  which makes a handoff repaint it for free.

**Two columns, because M7 made practice a match you can lose**
- A kill off a champion bot goes through the whole shot path and is a real kill.
  Counting it beside a kill off a person makes a lifetime record mean nothing;
  throwing it away leaves anybody with nobody to play an empty armory for ever.
- So every counter exists twice - `people` for a match where every chair held a
  person, `practice` for anything with a bot in it, the range dummies included.
  The bucket is latched per match and sticky: a match cannot be half of each.
- `combined` is **derived, never stored**. Three numbers where two would do is
  three numbers that can disagree.
- Each peer records only its own chairs, off the host's authoritative answer. No
  stat crosses the wire, and two peers cannot both count the same kill - the
  paired run checks that the kills and the deaths add up to the same number.
- A no-scope is a kill fired **before the snap window opens**, not merely outside
  it. There are three ways to shoot here: at the hip, inside the window, or past
  it into the sway. A shot taken after the window closed is a patient shot, and
  if the window itself counted then every kill in the game would be a no-scope.
- Committed at every round boundary, not only at the end, so a match somebody
  walks out of still counts the rounds it finished.

**A save is written through a temporary file, never over the live one**
- The obvious implementation truncates the real file and then writes, so a crash
  or a full disk in between leaves a zero-byte record. This is one of the few
  places the game can lose something a player cannot get back.
- The new content goes to a temporary path, is parsed back to prove it is
  readable, the previous file is kept as a backup, and only then does the
  temporary one take its place. `open()` falls back to the backup.
- A file that will not parse is moved aside as `.corrupt`, not deleted and not
  reused: refusing to save over it would mean a player whose file broke can never
  save again, and deleting it throws away something somebody might repair.
- JSON on purpose. A binary `Resource` would be smaller and would also make "are
  the stats persisting" a question nobody can answer without the game running.

**The armory**
- `scenes/ui/armory.tscn`, reached from the lobby with a button or `A`, Esc back.
  A **Camo** tab with horse and rifle pickers over two live turning previews -
  two viewports, because the horse is 2.7 m and the barrel is 5 cm thick and in
  one frame either the rifle is a line or the horse is off the edge - and a
  **Record** tab showing both buckets, filterable by 1v1, 2v2 or combined.
- A profile per local slot, because M6 made two people on one sofa genuinely
  separate and their paint is the one thing that is purely theirs.
- Flushed on every change rather than on the way out: a few hundred bytes, and
  nobody should lose a camo to a closed window.
- "Bare - no paint" is an entry at the end of each picker. It is what the game
  looked like before M8 and somebody will prefer it.
- Everything is unlocked, per the standing direction, behind
  `UnlockRules.all_unlocked`. The criteria are authored on the shipped camos
  anyway and `owns` already reads the **people** bucket, so turning unlocks on is
  a flag and a backend. The unit tests drive it with the flag **off**, because
  the shipped behaviour proves nothing about the day it is turned on.

**Decided, and worth knowing**
- `--camo=HORSE,RIFLE` overrides the save **without writing to it**. A flag is
  for a screenshot or a harness run; the armory is where a choice is made. A flag
  that rewrote the save would mean taking one screenshot silently changed what
  you wear next time.
- `--stats-path=PATH` points the save somewhere else, for a check that must not
  play into the player's real record.
- `CamoDresser` is a node of its own rather than code in the arena scene, so
  `tools/armory_check.sh` exercises the same rule the game does. A reimplemented
  rule is the one thing a check must not do.
- `CamoLibrary` is an explicit list of paths, not a directory scan. The promise
  that two peers have the same set of camos is what lets a loadout be an id, and
  a scan of `res://` silently returns fewer camos in a packaged build than in the
  editor.

**A cosmetic change that moved the bullets**

The one worth reading. M2's shot check started failing its own coverage floor -
it requires 75% of resolved shots to find a rider, or it refuses to claim it
tested hit registration - at 0 ms and at 250 ms. Hit registration itself was
never in doubt: zero unexplained divergences at every latency, and both peers
always agreed about every zone. But the sweep went from landing 13 to 15 hits in
17 to landing 11, and the nearest hit moved from 286.6 m to 286.4 m.

- It reproduced on an idle machine, three runs out of three, so it was not
  contention and not noise. Stashing the milestone in the same tree put it back
  to 15 of 17, which ruled out the environment and left the code.
- It was **not** the paint crossing the wire: removing every loadout RPC changed
  nothing. It was **not** the shader or the materials either.
- It was `Loadout.starter()`. The views asked what the starter camo was in
  `_ready`, which runs inside `MatchSim._spawn_mounts`, which runs **before the
  session connects** - and answering it meant loading all eight camo
  definitions. Eight resource loads on the match-startup path shifted the
  handshake by enough to change the tick each peer recorded the lanes filling
  on, which shifted its rider's input phase, which moved both riders. A purely
  cosmetic lookup moved the geometry of the match.
- Fixed in three parts. `CamoLibrary.STARTERS` names the starter ids as
  constants, so "what is the default" loads nothing; `by_id` reads one file
  instead of eight, found by file name; and the views paint flat greybox until a
  table is actually published rather than asking for a default.
- The loadout exchange is now **coalesced and deferred** by half a second
  (`PAINT_SETTLE_TICKS`) rather than riding along with every republication of
  the seat mapping. A handshake moved that mapping several times and each move
  was its own broadcast of the same four camos. Nobody can ride during that
  half-second, so there is nothing to see.
- `tests/sim/camo_test.gd` now pins it: naming the starters must read **nothing**
  off disk and painting one camo must read **one** file. Confirmed to fail, with
  "naming the starters read 8 definition(s) off disk", when the eager version is
  put back.
- Measured after the fix: 14, 14 and 17 of 17 at 0 ms, and 15 and 16 of 17 with
  no clamped rewinds at 250 ms, with the geometry back where M7 had it.

**Three faults found while building the check**
- The first paired run reported that the two peers disagreed about who was
  wearing what. They did not: the host's table was being read **after** the
  client disconnected, at which point the empty chair correctly reverts to the
  starter paint. The check now reads the arena while every peer is still in it.
- The second reported a client wearing the starter on its own chair. Also the
  check: it finished a fixed 180 ticks after the lanes filled, and a peer's
  declaration only lands after netfox's clock sync - a second or more later. That
  is the worst kind of threshold, passing on a fast machine and failing on a
  loaded one, so the run now **waits for the paint table to settle** and the tick
  budget is only the timeout.
- The armory's two preview cameras were positioned and then aimed with
  `look_at` **before** being added to the tree. That call is an
  `ERR_FAIL_COND` on a node outside the tree, so it did nothing and both cameras
  kept pointing down their own -Z at empty space. Nothing could have caught it:
  the check is headless and never opens the screen, and a screenshot would have
  shown it only to somebody looking. `tests/client/armory_test.gd` now stands the
  scene up headless and asserts each camera actually looks at its subject -
  confirmed to fail, with the exact vectors, when the two lines are swapped back.

**Verification** - `tools/armory_check.sh`, six runs, and M8's done-when
- A 2v2 against bots: every mesh in the arena read back against the published
  table. The hide and the barrel carry the camo's own pattern, palette and scale;
  the banner, the pole, the body and the plate carry no paint at all.
- `--camo=bare`: no paint really is the greybox the game had before M8, not a
  dark camo.
- Two processes wearing different camos over an 80 ms / 5% link: both end up
  painting all four chairs **identically**, and each sees the other's choice.
- A match against a knight, played to its end, then the save parsed off the disk
  by code that did not write it: one match played, one kill, one headshot, one
  round won, all in `practice` / `1v1`, with nothing in `people` and nothing in
  `2v2`.
- A second match into the same file: it holds two matches and the run still
  claims only one, which is the accumulation claim a single run cannot make.
- Two real players, no bots: the other bucket fills instead, and between them
  they record exactly one match win, one kill and one death.
- 408 unit tests, up from 374. No shot divergences in any run.
- **Deck profiling is still owed.** M8 changed what the horse and the rifle are
  drawn with, which is the first shader this project has put on a moving mesh, so
  the numbers matter more than they did. `--profile` is in the shipped build; see
  below for the command.

## 0.8.0 — M7: bots and practice (2026-11-08)

Practice is now a match you can lose. Every empty chair fills with a bot, and
what sort of bot is a rule the host picks: dummies, mobile targets, or a duel
bot that shoots back in three tiers. Standing dummies at every pass range are a
separate switch, for learning what 380 m looks like through a scope.

**A tier is a set of human limits, never a hit roll**
- `BotDifficulty` is seven numbers a person has: how long it takes to notice,
  how fast it can swing a rifle, how precisely it holds one, how well it times
  the snap window, how much speed it gives up to settle the sway, how far out it
  will try, and whether it believes it can take the head.
- A bot writes the same `RiderInput` a player does and fires through
  `MatchSim.fire`. There is no second kind of bullet: the same accuracy curve,
  the same bolt, the same ammunition, the same rewind. Nothing downstream knows.
- **Nothing is random.** Aim wander is a sum of sines in the tick and shot
  timing is a hash of it, so a practice run is repeatable - otherwise a tier
  that looked harder than another one was a tier that got luckier.
- Nothing in the bot even reads its own hit count. A bot that knew its hit rate
  would be a bot correcting toward one.
- Measured through the shot path over the same seeded run: hit rates of 10%,
  16% and 47%, and kills of 1, 3 and 9. A squire's shots land 133-350 ms into
  the scope-in with half outside the window; a champion's sit at 233-250 ms and
  every hit is a head.
- Those runs suspend the ammunition economy so a hit rate has shots behind it.
  With nothing turned off, on the 500 m ladder, a knight takes 9 shots, lands 5
  and **kills you**.
- **The champion is probably too strong.** With the harness shooting back it
  landed 26 of 30 and won 9 rounds to 2 - against a rider that puts its reticle
  exactly on the head and fires inside the window every cycle. That is a
  measurement, not a balance pass, and the first thing a playtest should do is
  turn it down.
- No magnetism for bots. `AimAssist` exists so a thumbstick stays competitive,
  and a bot has no thumbstick.

**A head at 500 m was being decided by rounding, and had been since M2**
- `Vector3` holds 32-bit components, so `b*b - (mm - rr)` at 500 m subtracts two
  numbers near 250,000 - where representable values are 0.031 apart - to produce
  an answer of 0.029. Against a 0.17 m head it returned +0.031 dead centre,
  exactly 0.000 at 0.14 m **and** 0.169 m off, and -0.031 at 0.25 m off. No
  resolution anywhere inside the head. A ray straight down the axis of a 0.12 m
  arm at 500 m came back a clean miss.
- It failed quietly: the zone was plausible, and the shooter and host always
  agreed because both ran the same broken arithmetic - so M2's done-when was
  satisfied the whole time. The only symptom was long shots that felt like they
  should have landed.
- Every existing ray test was written at a few metres with the volume dead
  ahead, which is exactly where the cancellation is exact. It takes range and an
  angle together, which is what a dummy standing at 500 m turned out to be.
- The sphere now takes the perpendicular miss distance; the capsule is written
  as cross products. Both change sign exactly at the radius.

**The magnetism was pulling controller players onto the horse**
- It aimed at the torso capsule's centre, 2.05 m. The horse's neck tops out at
  2.135 m and a sight sits at 2.12 m, so that shot resolves as `ZONE_HORSE` at
  500, 380, 280, 200 and 140 m - every separation on the ladder.
- The feature exists so a thumbstick and a Deck stay competitive with a mouse,
  and it was dragging the reticle onto cover. One named point,
  `Hitboxes.CHEST_POINT`, now serves the assist and the bots. The bots found it
  by landing every early hit on the animal.

**The plate could not reach what M5 says it covers**
- M5's decision is the primary's head *or* the second's chest, and the unit test
  pins both - by writing `shield_pitch` directly. Through input neither a player
  nor a bot could get there: the swing follows the clamped aim, a rifle's pitch
  stops at 25 degrees, the plate's arc is 60. The plate topped out 0.18 m below
  the head, for the whole of M5 and M6, with the test passing.
- The clamp now follows the instrument. An arm holding a plate overhead is not
  holding a rifle. The cost is honest: aim is also where you are looking, so a
  second screening high cannot read the field while it does.

**One plate, one job, one pass**
- The first bot second chose what to cover every 320 ms. The two positions are
  100 degrees apart and the plate swings at 150 deg/s, so it spent whole passes
  in transit and arrived at neither: in the line on 14 of 552 chances.
- docs/DESIGN.md already said it - the second chooses *every pass*. It now takes
  a job when the threat comes inside the range a plate matters at and keeps it:
  361 of 368 chances with the plate where it meant to be.
- A second fault hid under the first. Covering a head behind and above the pivot
  asks for a nearly vertical plate, and a vertical vector has no horizontal part
  worth taking an angle of - the yaw was float noise, clamped to the edge of the
  arc, parking the plate 0.48 m to one side. It comes from the bearing to the
  muzzle now.
- The glass is a question about range, not about the enemy's scope. The first
  version raised it whenever no rifle was currently up, which is almost always:
  a quickscope is 300 ms, shorter than any tier's reaction. A second that waits
  to see a scope has already been shot.

**Standing dummies, which are a different thing from a dummy in a chair**
- A chair cannot stand still - `min_speed` is 8 m/s - so a dummy chair is a
  rider on a known line at a known pace, for learning the damage zones.
  `PracticeRange` is the other half: ten targets, one per pass range on each
  outer edge, which really do not move.
- They stand outside the rails, so switching the range on cannot change a duel.
  A hit gives a zone and a range and nothing else: no lane, so no condition to
  apply it to, so no kill and no score.
- They are built from the hitbox constants and `ArenaBuilder` raises its meshes
  from the same numbers, so what you see is what you shoot - the discipline the
  barrier and the rails already kept.
- **The range boards are painted on, not stuck to the screen.** The first
  version used a `fixed_size` Label3D, which keeps text the same size in pixels
  at any distance: ten of them smeared into an unreadable line along the
  horizon, and scoping at 14 degrees blew each one up until it filled the scope
  and hid the target behind it. A practice range that makes it harder to see
  what you are shooting at is worse than no range. They are sized in metres now
  and stop drawing past the longest pass. Every automated check passed
  throughout, because none of them renders anything.
- Hit at 465-492 m in the check, with the shooter's prediction and the host's
  resolution agreeing on every one.

**Picking a bot is a rule, like the team size**
- `MatchRules.bot_key` and `practice_range` travel with the seat mapping, so a
  client watching a practice match knows what it is watching and M9's migration
  can carry it. One key for the kind and the tier together: a tier means nothing
  for a bot that does not shoot.
- Lobby rows for both, and `--bot=KIND` and `--range` on the command line. An
  unknown key is named rather than ignored.

**Also**
- The in-arena debug overlay had been announcing M6 since M6.

**Verified**
- `tools/bot_check.sh`: eleven runs. Dummies and mobile targets fill every chair,
  fire nothing and die to the harness three times each; the three tiers fire
  through the whole shot path and get harder down the table; a knight kills the
  rider under the shipped rules; a champion with the harness shooting back took
  the match 9:2; a lone host rides a 2v2 against three bots with its own second
  screening 176 of 186 chances; the range resolves bodies at 465-492 m with no
  score and no divergence; and a 2v2 over an 80 ms / 5% link gives each player a
  bot second, 360 of 367 chances screened, with both peers agreeing at every
  sample tick about the match and about the chair nobody is sitting in.
- 326 unit tests, including the tier table's ordering, the long-range ray
  resolution, the assist's aim point at every separation, and the plate reaching
  the head through input.
- Both exports, on the GPU under the Mobile renderer. The Linux build ran solo
  practice with the range out and a knight killed the player - wound at tick
  491, kill at 580. The Windows build under Wine did the same against a
  champion, which took 149 ticks.
- Screenshots at 1280x800: the dummies read as silhouettes on posts down both
  edges, with legible range boards, scoped and unscoped.

**Not done in M7, by design**
- **The feel of any of it.** Nobody has played against a champion, and the
  numbers say it beats a machine that never misses. Whether a squire is a useful
  first opponent, and whether the gaps between the tiers are in the right
  places, are questions for a sitting.
- **Deck-class hardware**, now owed by four milestones. M7 is the first version
  where the number might actually move: up to three bots to simulate and ten
  dummies to draw.

## 0.7.0 — M6: two players, one machine (2026-11-08)

Two people can now play on one screen, side by side, and join an online 2v2
together as one team. The milestone is mostly about a single assumption that had
been true since M1 and stopped being true: that a peer is a player.

**A seat's owner becomes a peer and a slot**
- `SeatTable` is the one place the rule lives, and it is tested without a
  window, a session or four processes. A peer may now hold two chairs, told
  apart by which of its players is in them.
- **The shot names its seat**, and the host checks the sender owns it. It used
  to derive the shooter from the sender — unambiguous while a peer had one
  chair, and a quiet disaster with two: the second player's shots would all have
  been resolved from the first player's rifle, at the first player's position,
  with the first player's aim. Both halves of the screen would have looked
  right.
- **Readiness is per chair.** A machine with two players waiting is two chairs
  not ready; declared by the machine, a pair would have put one chair on the
  line and the round would never have formed.
- **A leaving peer empties every chair it held**, not the first one found.
- A joining second player **sits beside the first** by default. The plain
  balanced order hands out primaries before seconds, which in a half-filled 2v2
  would have seated two people on one sofa on opposite teams.

**Side by side, which is a decision about the scope and is arithmetic**
- `Camera3D.fov` is vertical and `KEEP_HEIGHT` is the default, so a viewport's
  *height* maps degrees to pixels. Two halves of 640×800 leave the vertical
  field of view at 75° over the full 800 px: a rider at 500 m is exactly as tall
  on screen as in single player. Stacking them would have halved it, in the one
  mode where somebody is sitting next to you making the shot harder.
- The cost is horizontal view, about 62° instead of 96°. Spent deliberately: the
  tilt barrier is judged by its distance rather than read at range.
- **Every view is a `SubViewport`, single player included.** The alternative is
  two rendering paths, where the one most people play is the one the splitscreen
  checks never touch.

**A device is a filter over the action map, not a second set of actions**
- `InputDevice` keeps only the events of `project.godot`'s existing bindings
  that belong to one pair of hands, and polls them through `Input`'s per-device
  primitives. An action that gains a binding gains it for both players at once.
- **Nothing in the client layer may use `Input.is_action_just_pressed`.** It is
  global: either player's trigger reports as both players' trigger, and the bug
  it makes is not a crash — it is two riders firing at once, which reads as a
  netcode fault and is not one.
- Devices are **claimed, not assigned**: the keyboard holds the left chair by
  default and `P` frees it, a pad takes the next free chair with any face
  button and gives it back with Back. Mouse-and-pad, two pads and one player all
  work without configuration.
- A local pair may take **any two free chairs** — one team for the online 2v2,
  or opposite lanes for a couch duel.

**Hiding a rider's own parts becomes a cull mask**
- M4 stopped a rider drawing its own torso once the camera stood inside it, with
  `visible = false`. That is correct with one camera and wrong with two: it would
  blank a body the other player can legitimately see, and in a 2v2 that body may
  be the second riding 0.7 m in front of them. Each hideable part now has a
  render layer and each view clears the bits of the rider it is following.

**Three faults found by looking, all of them older than this milestone**
- **The second's own plate filled its own glass.** A second holds a 1.2 × 1.0 m
  plate at arm's length in the direction it is aiming, so a camera at its sight
  looks straight into it. Nothing had ever drawn that view — M5's second rode in
  a headless harness, and the screenshot tool only ever rendered a primary — so
  the role shipped unplayable from the one seat it is played from. The plate now
  goes with the torso, and only while the glass is up, which M5 already froze it
  for.
- **The ring on a second's glass described its primary's rifle.** The cone ring
  is how wrong the next shot might be, and a second has no next shot; drawn
  anyway it showed somebody else's cone, because the rifle belongs to the mount.
- **Magnetism had been throwing every frame since M5.** `AimAssist.aim_at` still
  called `Rider.pose()`, which the M5 Mount/Rider split removed, and the flat
  tuning offset it used stopped being the whole answer when a primary gained a
  raised sight. Every harness aims with `aim_from` directly and the screenshot
  tool frees the `LocalPlayer`, so the first thing to run the real input path
  since M5 was M6.
- And one found by the new check: **`seat_assigned` fired mid-mutation.** A
  listener was told the last chair had been claimed before the local seats had
  been rebuilt, so a pair readied one of its two players.

**Three processes to four chairs**
- `tools/split_check.sh` is M6's done-when: a splitscreen pair joins an online
  2v2 and fills lane B, played at 80 ms / 5% loss and again at 250 ms. All three
  peers agree that lane B's two chairs belong to one peer; the pair's two chairs
  aim up to 40° apart, which is the only evidence from outside the process that
  it is two players and not one played twice; every trigger is resolved for the
  chair that pulled it; and the round waits for all four chairs.
- The pair **joins** rather than hosts, deliberately: a pair hosting proves the
  two windows, and only a pair at the far end of a link proves the ownership.

**The frame budget, measured inside the shipped build**
- `--profile=SECONDS` is a flag on the game, not a harness in `tools/`: a Deck
  has no checkout, no pinned engine and no shell, and the export filter leaves
  `tools/` out. It reports frame-time percentiles and per-viewport GPU and CPU
  render time. `tools/perf_check.sh` runs one view against two.
- **Vsync is turned off while measuring**, or it measures the monitor: the first
  desktop run read 6.06 ms mean and 6.06 ms median, which is a 165 Hz panel.
- On this desktop (RTX 3080, Mobile renderer, 1280×800): one view 0.46 ms mean
  and 1.72 ms at the 99th percentile; two views 0.62 ms and 1.97 ms, with the
  second viewport costing about as much GPU time as the first. **This says
  nothing about a Deck**, which is what the target is written against and what
  is still owed.

## 0.6.0 — M5: two riders to a horse (2026-11-08)

A team is now a pair sharing one mount: a primary who drives and shoots, and a
second crouched in front of it with a plate and a glass. The round runs until a
whole team is down, and the survivor inherits the rifle.

**Two riders, one horse**
- The horse became a `Mount` carrying M1's rails scalars, and a `Rider` became a
  **seat** on it. 1v1 is a mount with the second chair empty, and all 210 of
  M4's unit tests pass unchanged through the split.
- **Both chairs always exist**, whatever the team size. netfox addresses
  replicated state by node path, and a client is told the team size only after
  its arena is built — so the tree is fixed and `MatchRules.team_size` decides
  only whether anybody is offered the second chair. It is also what makes a
  short-handed 2v2 ride 2v1 for free.
- Who drives and who carries the rifle are **functions of the tick**, not
  authorities. A handoff moves no objects and changes nobody's ownership: the
  survivor simply starts answering yes.

**The vertical stack, which the geometry had to be argued with**
- The decision was that a second screens its primary's chest and leaves its head
  reachable. Two identical bodies in line cannot do that — a torso tops out at
  2.70 m and a head starts at 2.69 m — and the first build produced a primary
  that could not be shot at all from the front.
- So **the second crouches 0.50 m**, which is the posture the role describes
  anyway. Its silhouette stops at 2.53 m: the primary's head is clear by 0.16 m,
  its chest is screened, and a hand's breadth of shoulder is clear too.
- The consequence is better than the decision asked for: **a round aimed at the
  screened chest is a round aimed at the screen's head.** Baiting the plate and
  killing the second are the same shot.
- **The rifle comes up, not the rider.** The sight sits at 2.70 m, clear of the
  second and still below the primary's own head — because a rider cannot both
  look over somebody and hide behind them.

**The second's kit**
- **A spyglass, held**, ranging whatever it is pointed at. Derived from
  replicated state on every peer and never sent, with a wander that is a pure
  function of the tick — so it needs no message, no RNG stream and nothing to
  carry through a host migration.
- **A plate** that is held flat to what is coming and carried through its arc,
  not tilted into it: a plate tilted 60° up presents its edge and stops nothing.
  One per round, spent by the first round it stops, remembered as a tick.
- **Passing a round was dropped.** Sharing a horse means sharing the chamber, so
  the pair have one count between them and the hand-off is not a mechanic.
- A wound costs the second what it actually does: a slower swing and an
  unsteadier glass.

**Four processes, four chairs**
- `tools/team_check.sh` is M5's done-when: a 2v2 round played by four real
  processes at 80 ms / 5% loss and again at 250 ms. All four agree at every
  sample tick about phase, pass, round, both sides and the score; the round's
  three deaths are dated identically everywhere, which is what the handoff hangs
  off; the plate is spent, the glass read, and no peer sees an unexplained shot
  divergence.
- Chairs are claimed on the line with `1`–`4`, where the other riders are
  visible — the same reasoning that put readiness there rather than in the menu.

**Three netfox faults, all of which looked already solved**
- **A synchronizer's input history holds one owner's input.** `record_input`
  replaces the snapshot rather than merging it, so the host's recording for an
  empty second chair wiped the client's submitted input every tick and the host
  rode that whole team at a flat 14.000 m/s. A mount now carries one
  synchronizer per rider.
- **A per-tick guard that remembered across rollback loops skipped a tick**,
  because netfox resimulates overlapping ranges. It cost three quickscopes in
  thirteen their snap window.
- **Prediction is set for every synchronizer on every assignment.** On a client
  the arena is built before the session exists, so every seat starts out looking
  locally owned; correcting only the seats that changed hands left an unclaimed
  chair predicting the opposing mount for the life of the match.
- And the round timeline was only broadcast when it *changed*, so a peer joining
  a round already under way sat in FORMING for the rest of it.

**Seen on the GPU**
- `tools/screenshot.sh TEAM=2` rides a 2v2 to a wipe at the Deck's 1280×800: the
  plate takes a round, the screen dies, the primary follows. Looking at the
  frames found the roster running off both edges of the screen and the glass
  line printing `NO RANGE` across the killcam's own caption.

## 0.5.0 — M4: the match, the HUD and the killcam (2026-11-06)

A match now starts in a menu, plays to first-to-3, shows the player what they
are fighting with, replays the kill that ended each round, and offers a rematch.

**The match ends**
- `MatchRules.rounds_to_win` (first to 3, best of 5) and a terminal
  `PHASE_MATCH_END` on the round timeline. The host decides at the end of the
  hold after a kill, so the last kill of a match gets the same killcam as every
  other one.
- The decision is arithmetic on the score, kept beside the rule: "first to 3
  takes the match" is a unit test rather than an argument between two processes.
  **No draw is reachable** — every round moves one lane's score by one, so two
  scores that rise one at a time cannot both reach the target. That is proved by
  walking all 15 reachable scores rather than by sampling.
- A rematch puts the score back to nothing on every peer and waits to be asked
  again, because a player who has just lost a match may be reaching for the door.

**A HUD, in the register the tone asks for**
- Heraldic pennants for the score, a herald for the phases, and plain text for
  the numbers a duel turns on: pass, chamber, condition. `docs/DESIGN.md` calls
  the tone a sincere medieval world with an MLG-nostalgia meta layer, and that
  line runs straight through a HUD.
- **It does not show the range.** The 2v2 second earns a "range + lead readout"
  by marking an opponent, so putting a live metre count on the 1v1 HUD would
  sell that role before it is built. What is shown is the pass and the
  separation it *began* at, which is public knowledge off the ladder.

**A killcam replayed from recorded poses**
- Both riders are rebuilt from a local ring of rails scalars and a second
  `CameraRig` is pointed at the killer, so the replay uses the same pose
  function, rifle mount and scope blend as the ride. The shot comes from the
  host's own answer — origin, direction and impact point — so the tracer in the
  replay is the tracer that killed somebody.
- Recorded by every peer from its own view and **never sent**. A killcam is a
  picture, not a claim: the host already resolved the shot, so nothing about the
  match depends on what the replay shows.
- The ring **costs a slot per skipped tick**. The recorder runs once a frame, so
  at any frame rate under 60 the ticks it is handed skip, and closing those gaps
  up silently shifted every older sample onto its neighbour's pose.

**A lobby**
- Ammunition rule, rounds a pass, match length, host, solo practice, join. The
  command line still does everything it did, and a flag that names a rule is
  shown in the panel rather than silently overriding it.
- Readiness is asked for on the line rather than in the menu, where the other
  rider is visible. `S` for solo practice had been advertised on the boot screen
  since M2 and wired to nothing.

**Two camera bugs the killcam's first frame exposed**

Both pre-dated M4 and both only showed mid-scope-in — which is exactly where a
quickscope fires, so freezing a frame at the kill is what made them visible.
- The third-person orbit was damped from the camera's own position, which is
  that orbit already lerped toward the sight. Scoping in fed the scoped position
  back into the orbit and collapsed it onto the rider, so `looking_at` pointed
  nearly straight down and a slice of that tipped the view at the ground.
- The camera reached the sight only at full zoom, spending the scope-in a few
  centimetres inside the rider's own chest. It now leads the zoom and is on the
  sight by ~160 ms, before the snap window opens at 180 — so the design's "the
  scoped view is the shot line, exactly" holds for every shot worth taking. The
  rider also stops drawing the parts the camera stands in: torso and banner,
  never the horse or its neck, which a rider must be able to see blocking a low
  shot.
- Related, in the simulation: **the rifle comes down when the horse stops.**
  Scope time only advanced while riding, so it froze at whatever it held when a
  round ended, and a player scoped as the kill landed watched the killcam and
  the scoreboard through a stuck scope.

**Verified**
- **210 gdUnit4 unit tests**, up from 184: the match arithmetic and its
  no-draw walk, the terminal phase, the rules over the wire, and the replay ring
  — gaps, resimulation, overwrite, and a sample putting a ghost back exactly
  where the rider was.
- **`tools/match_check.sh`, M4's done-when**: a first-to-3 match played to its
  end by two real processes, then a rematch. At 80 ms / 5% loss and again at
  250 ms: both peers ended 3:0, both stopped on the same tick (1604 and 1603),
  both put a fresh round on the line, 112–113 sample ticks agreed on phase, pass
  and round, and no shot was resolved differently from what its shooter
  predicted. It found the rematch never starting.
- A score mismatch beside a round ending is counted as **lag, not
  disagreement**: the result travels as a message, and when the match stops is a
  timeline entry rather than a function of the score, so both arenas stop
  together whatever each believed on the way there.
- **`tools/screenshot.sh`**, new: rides a scripted pass to a kill on the GPU at
  1280×800 and writes PNGs of the lobby, the line, the charge, the scoped view,
  the killcam and the scoreboard. The manual half of a milestone needs eyes, and
  a headless harness has none — all three M4 bugs above were found in those
  frames.
- `F3` hides the debug overlay, because "is the HUD readable" cannot be answered
  with ten lines of netcode diagnostics over the top of it.

**Not claimed: Deck-class hardware, again.** `docs/DESIGN.md` schedules Deck
profiling at M4, M6 and M11. The frames above were captured at the Deck's
1280×800 on a desktop GPU, which answers the layout question and not the
performance one. It is now two milestones owed.

## 0.4.1 — M3 revision: the lists define the pass (2026-11-06)

Two changes to the round, after the first build was played. The barrier is now as
long as the pass, and the turnaround hands both riders an even start.

**The barrier is exactly as long as the pass**
- 500 m down to 140 m, closing in with the ladder, instead of a fixed 120 m.
  Riders begin a pass level with its two ends and close alongside it the whole
  way: the lists define the pass rather than decorating its middle.
- Through a turnaround the lists are **withdrawn altogether** and re-laid at the
  next pass's length. That is what lets a rider cross the centre line wherever
  its pass left it, and it leaves the turnaround with no cover in it at all —
  which is what the phase is for.
- So the barrier is something a shot must be resolved against **as it stood on
  the tick it was fired**. Its length is a pure function of the shared timeline,
  derived identically by the shooter and the host, exactly as a rider's side and
  heading already were. `StaticWorld` builds the barrier per query rather than
  keeping it in the box list, and the arena's mesh follows the same number, so
  what you see and what stops a bullet remain one set of numbers.

**The turnaround is the game's, and hands back an even start**
- A pass ends when both riders have withdrawn as far as the next pass's start
  line. The turnaround then wheels each one through 180°, crosses it to the other
  side, and leaves it on that line.
- **Throttle decides the shooting and when the crossing happens, and never where
  the next pass begins.** Measured: every pass now starts at exactly the ladder's
  separation with both riders on the same mark — 380.0 m, both at 160.0 m — where
  before it drifted with how they rode (385.9 m).
- A horse only ever travels the way it is facing, which is what decides the order
  of the movements and why they are driven by where the rider is rather than by
  the clock: one short of the line runs out to it and then wheels, one that
  overshot wheels first and canters in. The first attempt spun everyone on a
  fixed schedule and then hauled them to the line, which reversed a horse 100 m
  at a canter.
- A turnaround is no longer a fixed length. The host measures what is left to
  cover when it schedules the turn and puts both ticks on the timeline, so every
  peer reads the same duration off the same two entries. In practice it is now
  the 3 s minimum, because the riders have already done the withdrawing.
- `heading` joined the replicated state, for the same reason `side` did in
  0.4.0: deriving it from the timeline only works while a turnaround runs to a
  fixed schedule, and once *when* a horse spins depends on *where* it is, the
  heading is simulated — and anything simulated has to roll back.

**A capped withdrawal measured longer, not shorter**
- Bounding the ride-out at 6 s looked like it would keep the early passes moving.
  It did the opposite: ground the player no longer gallops has to be cantered by
  the turnaround instead, at a slower scripted pace. Measured 19.3 s between
  passes against 16–23 s uncapped, where the player is riding for nearly all of
  it rather than watching.
- The cap is gone. A rider at its slowest still reaches the line, so a ride-out
  always ends, and the rail-end backstop still makes a draw unreachable. How long
  a withdrawal takes is the player's choice now, paid for with an exposed back.

**Verified**
- 184 gdUnit4 unit tests: the barrier's length per pass and its withdrawal
  through a turn, that no barrier stands where a rider crosses over, that the
  pair's gap survives the swap exactly, and that a sprinting rider and a cruising
  rider finish the turn on the same line at the ladder's separation.
- `tools/round_check.sh` at 80 ms / 5%: two rounds, both passes starting at
  exactly 380.0 m with both riders at 160.0 m, host and client agreeing on phase,
  pass, round and sides at every sample tick.

## 0.4.0 — M3: round and pass flow, ammo, wounds (2026-11-06)

Milestone M3 complete: a full 1v1 round plays to a kill, verified as two real
processes over an 80 ms / 5% link.

**The round, as a timeline**
- `round_flow.gd` holds the round as a list of phase entries keyed to ticks -
  FORMING, ROUND_START, CHARGE, CROSS, TURN, ROUND_END - rather than as a
  current phase. The host schedules each transition for a tick a little ahead
  (`phase_lead_ms`, 200 ms) and every peer derives its phase from the same list,
  which is what lets a resimulated tick give the same answer twice.
- Broadcast whole whenever it changes, for the reasons the lane mapping is: it
  is idempotent, a late joiner needs no catch-up path, and M9's migration can
  republish it unchanged.
- The pass ladder descends 500 → 380 → 280 → 200 → 140 m and holds at 140.
  `turn_lane_margin` forces a turn when a rider runs short of rail, which is
  what makes a draw unreachable: a pair drifted off centre could otherwise ride
  out forever without the gap ever reopening far enough.
- A kill ends the round, the win is counted, and a fresh round forms three
  seconds later. First to 3 is M4's to declare.

**The turnaround: riders swap sides of the tilt**
- "Left shoulder to left shoulder" and "a barrier down the middle" only hold
  together on the way back if the barrier changes hands, so each rider wheels
  around the end of the tilt and rides the other side. Both swap on the same
  tick, so the two are always on opposite sides and one set of geometry
  describes every pass.
- `RailsPath` now separates a **lane** (who you are: handed out with a peer id,
  seeds the rifle, keys the rewind history, never changes) from a **side**
  (which half of the arena you are riding, and so which way you point). They are
  the same number on the first pass, which is why M1 and M2 never had to know
  the difference.
- The swap mirrors the rider's distance onto the far rail, and is made at the
  one instant it moves nothing: the horse has been hauled to a stop and walked
  onto the tilt plane, so the lateral is zero and mirroring puts the rider back
  exactly where it stood. Asserted at 1e-6 m, not within a tolerance.
- The tilt is now `tilt_length` (120 m) centred on the crossing rather than the
  full 700 m lane, because a rider has to get past its end to cross over. It
  still blocks a low shot at the crossing, which is where it was always for.
- Both riders turn on one host-named tick, when the gap behind them reopens to
  the next pass's separation. Turning each at its own rail distance would reward
  sprinting out with free shots at an opponent still riding away.

**Ammunition is a match setting**
- `match_rules.gd`: the choices a match is played under, as opposed to its
  tuning. Three supply rules - a fixed count per pass (the default), the
  distance drip with unspent rounds carrying over, and the same drip emptied at
  every turnaround. `--ammo=fixed|carry|strict` and `--rounds=N` until M4's
  lobby picks them.
- The host broadcasts the rules on the same cadence as the lane mapping, so a
  late joiner needs no path of its own and two peers cannot play different ones.
- What a pass *starts* with is derived on every peer from the agreed charge tick
  rather than sent: it is a pure function of the rule and the pass. Only the
  drip's thresholds need the host, because only the host knows how far apart the
  riders really are.
- `ammo_economy.gd` keeps the drip: 400 / 250 / 120 m, once per pass, capped at
  3. A pass only earns the thresholds it closes through, so the closer the pass
  the less it hands out.

**Wounds, grazes and the horse**
- `damage.gd`: head kills, torso wounds and the second wound kills, a limb
  grazes, the horse blocks and is degraded, the shield (M5) blocks once.
- Damage is remembered as the **tick** it landed on, not as a count, so "how
  wounded was this rider at tick N" has one answer however often a resimulation
  asks - and a shot resolved late is read against the condition the shooter
  fired with.
- A wound costs 25% of the speed band, 60% more scope sway and 20% more bolt;
  a graze spikes the sway and fades. Horse hits cost 20% of speed **and of
  handling** each, flooring at 60%, and the horse never dies. Wounds and horse
  damage last the whole round.
- The speed *band* scales rather than its top: scaling `max_speed` alone leaves
  a badly degraded rider with a full brake faster than a full sprint, and
  braking to stabilise a long shot is the mechanic the penalty is meant to tax.

**Three faults that only came out of playing a round twice**
- **A one-off write to rollback state is not a state change.** Placing riders on
  the line at a round start was written between tick loops, and `distance`,
  `lateral` and `speed` are netfox rollback properties - so netfox restored what
  it had buffered and the placement vanished. The first round of a match looked
  fine, because there is no history to restore yet; the **second round began its
  first pass 229 m apart instead of 500**, wherever the previous one had ended.
  Riders are now held on the line inside the tick function, every tick of
  ROUND_START, which makes it idempotent and rollback-proof by construction.
- **A shot's prediction has to be keyed by who fired it, not just when.** Two
  riders quickscoping on a rhythm fire on the same tick routinely, and the first
  resolution to arrive was matched against whichever prediction sat under that
  tick - so a shot resolved exactly as predicted was reported as a divergence,
  having been compared with somebody else's shot. Keyed `(lane, tick)` now.
  M2's sweep could not see it: there, one peer fires at a time.
- **Both netcode harnesses were aiming in the wrong frame.** `aim_from` took a
  lane and now takes a heading, since a rider's heading is its own business from
  M3; the harnesses still passed `rider.lane`, which is an integer 0 or 1 where
  a heading of PI or 0 was wanted. Every shot missed. Fixed in both.

**The worst one: anything that indexes rollback state has to roll back with it**
- A turnaround mirrors a rider's `distance` onto the far side's rail and flips
  its `side` in the same instant - the two numbers only mean anything together.
  `side` looked derivable, being a pure function of the shared timeline, so it
  was a plain variable rather than netfox state. A rollback then restored the
  distance and not the side; the resimulation found the side already swapped,
  concluded there was nothing to do, and left the rider with an unmirrored
  distance on a mirrored rail.
- It struck only the rider whose input crossed the network - the only input late
  enough to force a resimulation - so **one rider mirrored and the other did
  not**, and a pass that should have begun 412 m apart began 9 m apart. `side`
  is now replicated state, carried in `MatchState` (format 4), and the display
  path derives only the heading, which is not state and so has no transition to
  miss.
- The fix has a visible price: a remote rider's side now arrives with its
  distance instead of being worked out locally, so a client is a tick or two
  behind the host at the instant it changes - two sample ticks in 599. That is
  the right trade, since the alternative pairs a present-tick side with a stale
  distance. `tools/round_check.sh` counts a mismatch that straddles a swap as
  lag and one anywhere else as a fault, rather than allowing a budget of
  disagreeing ticks.
- Three things hid it: it needs a resimulation to land on one tick of a
  three-second turn, it needs a drip supply rule (only there can a rider spend
  three rounds in one approach), and it needs those rounds to hit horses, since
  a pair at the -60% speed floor rides slowly enough for late input to matter.
  The default rule never reproduced it in four runs.

**Two more, from running the round check a second time**
- **A transition announced for `now` is one two peers disagree about.** Every
  phase change is scheduled a little ahead; the round start was the exception,
  and for the two or three ticks its message took, a client was still in the
  previous phase - briefly disagreeing about which side of the tilt each rider
  was on, because a round start puts them back on their own. One sample tick in
  320, and not benign: a shot resolved in that window is resolved against a pose
  the shooter never saw. The round start now gets the same lead as everything
  else.
- **Two riders can kill each other, and crediting both is a draw.** A tick
  apart, at a closing pass where both had a round left. The guard against a
  second round end looked at the phase in force - still CHARGE, since the end is
  scheduled ahead - so both kills were credited and the score moved for both.
  The first kill now decides the round; the second rider still dies, but the
  scoreboard is not a function of how many bodies. Not a rare case: both drip
  runs of the round check produced one, and both came back two kills and one
  win, 1:0.

**The horse's neck shields the chest**
- At every separation on the ladder, a level shot at the **centre** of a
  charging rider's chest resolves as the horse: the neck's top (2.135 m) sits
  above that point (2.05 m) and below the chest's upper edge. So there is a
  vertical ordering - chest centre blocked, upper chest (2.5 m) a wound, head a
  kill - and all three of it decide how a round is won. That is the design's "horse
  body blocks shots and protects the rider" falling out of the geometry rather
  than being special-cased, and it decides how a round is won. Pinned by a unit
  test.

**Verified**
- `tools/round_check.sh` (new): a host and a client ride a full round to a kill
  over an 80 ms / 5% link. Two passes and a turnaround to a headshot, the win
  recorded, a fresh round formed - and host and client agreed on phase, pass,
  round **and both riders' sides at all 320 sample ticks**. It runs the economy
  and the damage model on, where `shot_check` switches both off, so M2's
  hit-registration headline is re-asserted under M3's conditions: no
  divergences.
- All three supply rules drive a round to a kill over the same link, each with
  every sample tick agreeing on phase, pass and round. The two drip rules need a
  longer run (`TICKS=9000`), because they let a rider spend three rounds in one
  approach and a pair of shot horses rides at half the closing rate.
- 176 gdUnit4 unit tests, up from 97: the round timeline under rollback, the
  pass ladder and the unreachable draw, the turnaround's geometry, its
  continuity and the pair's gap across the swap, the three supply rules and the
  wire format, the damage table, the condition penalties, and the horse's neck.
- The M1 ride check and the M2 shot check still pass across the latency sweep,
  including the rewind-window clamp at 600 ms and the below-ENet proxy run.
- Both exports built and run. The Linux export plays a round on the GPU
  reporting `Vulkan 1.4.351 - Forward Mobile`; the Windows export under Wine
  reports `Platform: Windows` and rides the full ladder - pass 1, cross, turn,
  pass 2, turn, pass 3.

**One flake, recorded rather than smoothed over**
- The below-ENet proxy run of the shot check clamped 2 rewinds at 80 ms round
  trip once in five runs, where the 250 ms window should not engage until past
  500 ms. Three consecutive standalone runs clamped none, and the failure came
  inside a full suite run on a busy machine - which fits the cause: through the
  proxy, loss and retransmission are real, so a stalled reliable packet can
  leave a client's view time more than 250 ms behind the host. The headline
  assertion held in the failing run too. The check is left strict rather than
  given an allowance, because a budget of clamped rewinds would hide a real one.

**Not done in M3, by design**
- No HUD (M4): the on-screen overlay now shows the phase, pass, score, ammo and
  wounds, but it is still an instrument rather than something to fight with.
- No killcam, no match end, no first-to-3 (M4). Round wins accumulate in
  `MatchState` and nothing reads them yet.
- Nobody has ridden a round by hand. The turnaround's three seconds, the 200 ms
  phase lead and the default supply rule are unplayed numbers. Deck-class
  hardware is still untried, as it has been since M2.

## 0.3.1 — M2 playtest: the snap window gets a second edge (2026-11-06)

The manual verification M2 left owed has been played, on mouse and controller in
one sitting. Three of the four things it was meant to answer held; the fourth
turned out to be a number this project invented rather than one the plan
specifies.

**Held, unchanged**
- **The two inputs felt close enough to call even**, so no magnetism value
  moved. That is the risk `docs/DESIGN.md` singles out for M2 — friction plus
  pull keeping a thumbstick competitive without doing the aiming — and it is
  the first evidence either way.
- **A held scope was usable close and useless long**, which is the three-way the
  sway numbers are meant to produce: snap window for long shots, braking for a
  steady long hold, galloping hold for close work only. `sway_amp_deg` stays at
  0.22.
- **A rider at 500 m was readable scoped and findable unscoped**, so the
  heraldic banner is earning its place as a spotting aid.

**Did not hold: the snap window felt generous — shots landed whatever the
timing.** Measuring it found an asymmetry rather than a width.

Firing early ate the full 6° cone: 30 ms early is a 1° cone, which at 490 m is
an 8.5 m miss. Firing late met a sway ramping in over 400 ms, so a shot 50 ms
late still landed inside a chest at 490 m and one 68 ms late was still a hit.
The perfect band was really **188 ms wide, not the 120 ms the window claims**,
and all the slack sat exactly where a player naturally lands — waiting until the
scope feels settled. The window had one edge.

- `sway_ramp_ms`: **400 → 130**. This is the real fix, and the number was never
  in the plan: it was invented with the comment "slow enough that a shot a hair
  late is punished a little rather than completely", and that comment was the
  bug. The band is now 122 ms, nearly all of it the window itself, and a shot
  30 ms late is already an edge case.
- `snap_end_ms`: **300 → 280**, so the window closes as the scope finishes
  seating (`scope_in_ms` is 260) — which is what firing "as it settles" should
  mean. A deliberate deviation from the plan's 180–300.
- Both edges are now pinned by a unit test stated in metres at 490 m: a shot
  30 ms early and one 50 ms late must each be further off than a torso is wide
  there. The asymmetry cannot come back quietly.

**Half of "it feels generous" was the window being invisible.** The overlay ring
showed only the spread cone, so it vanished when the window *opened* and never
came back — firing on time and firing 200 ms late looked identical. Cone and
sway now share the ring: wide at the hip, closing as the rifle comes up, gone
for the window, back as sway ramps in. **The ring disappearing is the window.**
Below about a fifth of a degree the ring is floored just outside the aiming pip,
because a true-scale ring there would be a dozen pixels and hidden underneath
it — there it reports "you are no longer perfect" rather than a number.

**Verified**
- 99 unit tests pass, up from 97: the two new ones pin the window's edges.
- The shot check still fires every round inside the retuned window and still
  resolves 17 of 17 as rider hits with zero unexplained divergences at 80 ms /
  5% loss, so narrowing the window has not disturbed hit registration.

**Still not claimed: Deck-class hardware.** The snap window being hittable on a
Deck, and the 500 m read on a 1280×800 screen, are both about that machine, and
neither has been tried on one. The retune makes it a sharper question than
before — a tighter window is harder on a thumbstick — and `docs/DESIGN.md`
schedules Deck profiling at M4, M6 and M11.

## 0.3.0 — M2: rifle, scope and lag-compensated hitscan (2026-11-06)

Milestone M2 complete on its automated half: hit registration is honest at 0,
40, 80, 150 and 250 ms round trip with 5% loss — **zero unexplained
divergences** between what a shooter predicted and what the host resolved, at
every latency. The manual half, trying the quickscope rhythm on mouse and
controller, has not been played and is not claimed.

**The rifle** (`scripts/sim/`, still no input, cameras or rendering)
- The accuracy curve from `docs/DESIGN.md` as three separate régimes: a 6°
  cone at the hip, closing as the rifle comes up; exactly zero cone and zero
  sway through the 180–300 ms snap window; then a true aim with sway ramping in
  after it. Braking is worth about a third of a gallop's sway, so stabilising
  for a long shot is a real choice rather than flavour.
- **Nothing random is stored.** Spread is a pure function of the fire tick and
  the lane; sway is a sum of sines of the same tick. So there is no RNG stream
  position to replicate, to rewind with rollback, or to carry through a host
  migration — and the shooter and the host derive the same shot line from the
  same number with nothing sent between them.
- **Scope state is replicated; the bolt is not.** `Rider.scope_time` is
  ordinary rollback state advanced from a `scope` input, so it predicts and
  resimulates like lean does. The bolt is derived from the tick a shot was
  fired on, which both peers already have — replicating the cooldown instead
  would start it when the *host* heard about the shot, charging the shooter its
  own latency.
- Every number is in `resources/tuning/rifle.tres`. The ammo cap and the
  distance-gated chamber thresholds are declared there and unused: M2 fires as
  fast as the bolt allows, and the economy is M3.

**Hit registration**
- `RayMath` is analytic ray-vs-sphere, capsule, oriented box and ground, with
  no physics world anywhere. Godot's physics cannot be rewound, so the hitboxes
  are never colliders: they are numbers, and `Hitboxes` arranges them to match
  `rider.tscn` exactly.
- `HitboxHistory` stores the five rails scalars plus scope state per tick, not
  six transforms, and rebuilds the volumes on demand. It is written from inside
  `Rider._rollback_tick`, so a tick that gets resimulated overwrites its own
  sample rather than leaving the history describing a past the host no longer
  believes in.
- `LagCompensation` rewinds a target to the tick the shooter was looking at,
  capped at 250 ms, and runs the same accumulation the shooter's own prediction
  runs — riders in ascending lane order, the world last, so a distance tie
  resolves the same way on both peers.

**A shot is not rollback input, and the tick is what makes it safe**
Everything in `RiderInput` is continuous, which is why it can go unreliably: a
lost packet is covered by redundancy or by carrying the last value forward. A
trigger pull is one tick, must not be lost, must not arrive twice, and has a
side effect the simulation cannot take back. So it travels as its own reliable
message carrying the tick it was fired on, and that tick makes it idempotent —
`Rifle.note_shot` is a no-op for a tick it has already seen, so the shooter
charging its bolt and the host confirming the same tick back are one event.

**Six faults found by measurement, as in M1**

1. **netfox's `get_last_known_state()` is not a view time on the peer that owns
   the state**, though its documentation says it returns the current tick.
   netfox declines to broadcast state for a *predicted* tick — one it had no
   input for and carried the last one through — and only advances its
   latest-state tick past that guard. Right of netfox; it is refusing to send
   guesses. But it meant the host fired at what was on its screen and then
   resolved the shot against the rider as it had been up to five ticks earlier:
   **three shots in nine came back as a different zone, at every latency except
   zero.** Fixed by a definition rather than a workaround — if this peer owns
   the target's state it is looking at the present, so there is nothing to
   rewind.
2. **A client's fire tick is normally in the host's future, and clamping it to
   the present corrupts the shot.** netfox runs a client ahead of the host by
   about half the round trip so that input stamped forward arrives in time, so
   a client's current tick is 4–5 ticks past the host's over an 80 ms link and
   the shot message still beats the host there. Clamping it down resolved the
   shooter's own position two ticks stale — 0.3 to 0.7 m, twice the width of the
   chest being aimed at at 490 m — and because the fire tick also seeds the
   spread and the sway, **outside the snap window the host would have derived a
   different shot line from the shooter entirely.** Invisible to a test that
   only fires inside the window, where both are zero; found by tracing ticks.
   The tick is now kept as sent, and the shooter reports its own origin, speed
   and scope state, each bounded by how far it could have changed in the ticks
   the host is short.
3. **Making the host wait for that tick instead costs more than it buys.** The
   obvious fix — defer the shot until the host's clock reaches the fire tick —
   is exact and needs no bounds. It was built, measured and removed: waiting
   inflates the rewind by the clock lead, and at 250 ms round trip it consumes
   the entire 250 ms fairness window and starts denying shots at the top
   latency the design supports.
4. **A shot that arrives too late must be refused, not rewritten.** How late a
   shot message may arrive and how stale a shooter's view may be are different
   quantities; the rewind window bounds the second, and clamping the *fire tick*
   to it as well invented shots. A reliable message stuck behind ENet's
   retransmissions arrived **230 ticks late, nearly four seconds**, and was
   resolved at the oldest tick the window allowed — from a position its shooter
   had never been at, with the wrong seed and so the wrong spread, measured as a
   64 m gap. The fire tick is now kept exactly and refused only when the history
   no longer reaches it, about a second; those refusals are reported rather than
   counted as faults, because a shot lost to a stalled link is the link's doing.
5. **Shot ticks are netfox state labels, not the tick that was simulated.**
   Simulating tick *N* produces the state netfox files under *N + 1*, and
   `get_last_known_state()` speaks that language, so the history has to be keyed
   the same way. Key it to the simulated tick and every rewind lands one tick
   out — a third of a metre at a gallop, which at 500 m is most of a head.
6. **The host would have refused its own shots.** The shooter charges its bolt
   when it fires; on the host the authoritative path then saw a bolt that had
   just been charged and rejected the shot as still cycling. The host now lets
   the authoritative path do the charging, and only a client charges locally —
   which it must, or its next trigger pull waits a round trip to be gated.

Two more were tests rather than the game, and both are worth recording for the
same reason. The harness first asserted that the gap between a shooter's
reported origin and the host's record stayed under a hand-set limit — a limit
that had to be widened on every worse link tried, which is fitting a constant to
noise and recording an instrument artefact as a requirement. It now asserts on
the *overshoot past the host's own bound*, which is zero at every latency, and
reports the raw gap for information. And the harness had grown four
*relaxations* for the 600 ms case; three of them turned out to be symptoms of
faults 2 and 4, and fixing the causes took them with it. Only the hit-rate floor
was real, because the clamp turns hits into misses on purpose. A relaxation is a
claim about where a design stops working, and these were wrong about it three
times out of four.

Two smaller corrections fell out of the same work: the scope is **6.25×**, not
the ~5.4× in the plan (that is 75/14; what an eye reads is the ratio of the
tangents of the half-angles), and the greybox horse's neck turns out to be real
frontal cover for the rider's chest, so a frontal target is the head plus the
band of torso above it. Both are now asserted by tests rather than left to be
rediscovered.

**The scope, and where magnetism lives**
- Third person riding, true first person scoped, blended in one rig. Fully
  scoped, the camera sits at exactly the point the bullet leaves from and looks
  along exactly the line it travels, sway included — so there is no parallax to
  explain and no "it looked like it was on him". The zoom is interpolated in
  magnification rather than in degrees, because lerping the angle spends most
  of the animation in the wide end and then lurches.
- Sway moves the *view*, not the reticle: the world drifts under a fixed
  crosshair, which is both how the reference games read and the only version
  that stays honest about where the round is going.
- One `scope_overlay.gdshader` over the frame — surround, reticle, mil dots,
  hit marker, and a ring showing the live spread cone. It never reads the
  screen, so there is no screen-texture copy, which on the Mobile renderer is
  the expensive part of an overlay. The cone ring is not a debug aid: it is the
  accuracy curve drawn, so the snap window can be learned by watching instead
  of being explained.
- Magnetism is friction plus pull, applied on the shooter's own machine
  *before* the aim becomes input, and aimed at the torso, never the head. The
  host receives an aim and resolves along it exactly as if a mouse had produced
  it. Doing it host-side instead would be the server bending bullets, which is
  the version players can feel.
- **The controller layout moved.** Triggers are fire and scope, the shoulders
  took throttle and brake, and lean went to the left stick's Y axis — free,
  because a horse on rails has no forward and back. The old layout had no room
  for a trigger that fires, which a Deck needs.

**Practice mode, early and on purpose**
`--solo` (or `S` at the boot screen, or `B` in a running host) fills the other
lane with a rider that rides and never fires. It goes through the ordinary lane
mapping with a `BOT_PEER_ID` owner, so the simulation, the charge and the shot
path cannot tell it from a second player — which is what `docs/DESIGN.md` means
by practice never being a separate code path. M7 replaces what it decides, not
where it plugs in.

**Verified**
- `tools/shot_check.sh` runs two real processes that quickscope each other,
  putting each reticle exactly on the opponent's chest as that peer's own screen
  shows it and firing inside the snap window. Across 0/40/80/150/250 ms at 5%
  loss: zero unexplained divergences, with 94–100% of resolved shots finding a
  rider at ranges from 288 m to 491 m.
- Every shooter's account of its own state at the fire tick was inside the
  bound the host sets for it, at every latency and through both impairment
  instruments: **overshoot 0.0000 m**. The raw gap behind that bound is 0.0000 m
  through the in-engine wrapper and 0.70 m through the below-ENet proxy, where
  loss is real — the difference between the two instruments being exactly what
  M1 keeps both of them for.
- **The rewind cap is exercised, which the design's own sweep cannot do.** A
  shooter's view time trails the host by about its *one-way* delay, so the cap
  only engages past a 500 ms round trip. A `CLAMP=1` run at 600 ms cuts 7
  rewinds short and denies the shooter 5 hits it had predicted — counted
  separately from the headline, so a disagreement the bound caused on purpose
  can never pay for one nothing explains.
- **97 gdUnit4 unit tests**, up from 29: the ray maths against hand-computed
  answers (tangents, end caps, parallel rays, an origin already inside a
  volume), the accuracy curve, spread and sway determinism, the bolt, the hit
  zones, the rewind and its cap, and the ring buffer under resimulation.
- `tools/run_tests.sh` runs all of it — 97 unit tests, the netfox spike, five
  ride checks, five shot checks, the 600 ms clamp case, and both checks again
  through the below-ENet proxy where loss and retransmission are real. All
  passing.
- **Exports.** Both targets built. The Linux export runs solo practice on the
  GPU and reports `Vulkan 1.4.351 - Forward Mobile`, which is also the only
  place the scope overlay shader actually compiles — headless never builds it.
  The Windows export under Wine joined the Linux export host over the impaired
  link, and both peers agreed on the lane mapping and on the charge tick.
- **Not covered by the export check:** nothing has pulled a trigger in an
  exported build. The exports confirm the match forms, the resources load from
  the `.pck` and the shader compiles; the shot path itself is verified by the
  headless harness, which runs from the editor build. Firing in an export is
  part of the manual session below.

**Deviations from `docs/DESIGN.md`, all deliberate**
- **Static geometry is resolved analytically, not with `intersect_ray`.** The
  plan's reasoning — it does not move, so it needs no rewinding — is true, but
  a physics query would put half of each shot outside the unit tests and tie
  the one part that could do without it to the physics world. `StaticWorld`
  builds the boxes from `ArenaLayout`, and `ArenaBuilder` now raises its meshes
  and collision *from that list*, so the thing you see, the thing you ride into
  and the thing that stops a bullet cannot drift apart.
- **Three files the plan's tree does not have:** `ray_math.gd` (split out so the
  maths is testable on its own), `static_world.gd`, and `rifle_tuning.gd`
  (matching `rider_tuning.gd`). Plus `scripts/client/shot_view.gd`, split from
  the scope because a tracer hangs off the shooter's prediction and an impact
  off the host's answer.
- **A rider's legs have no hitbox.** They would sit inside the horse's capsule
  and never resolve, so a shot at leg height comes back as a horse hit — which
  is the plan's own rule that the horse body blocks shots and protects the
  rider, rather than a gap.
- **The banner has no hitbox.** It is a spotting aid; cloth on a pole stops
  nothing.

**Not done in M2, by design**
- **No damage.** A hit is registered, reported and drawn, and nothing happens to
  the rider. Wounds, the kill rule, horse degradation and the ammo economy are
  M3, and `MatchState` already carries the fields for them.
- No round or pass flow, no HUD, no killcam, no lobby — M3 and M4.
- No scope state for the *opposing* rider: aim is replicated so their rifle
  points correctly, but nothing shows that they have raised it. Nothing in the
  design needs it yet.

**Not done, and owed**
The manual verification `docs/DESIGN.md` asks for at every milestone: the
quickscope rhythm on **both mouse and controller in one session**, the snap
window hittable on a Deck, and the silhouette read at 500 m. `--solo` exists
for exactly that session. Every magnetism and sway number is an exported
tunable in `rifle.tres`, so the session changes data, not code.

## 0.2.0 — M1: authoritative rails riding (2026-11-06)

Milestone M1 complete: two clients ride the tilt convincingly at a simulated
80 ms round trip with 5% packet loss, verified from 0 to 250 ms and through two
independent impairment instruments.

**The simulation** (`scripts/sim/`, strictly no input, cameras or rendering)
- A rider's whole authoritative movement state is seven floats: `distance` and
  `lateral` along the rails, `speed`, `lateral_velocity`, `lean` and
  `aim_yaw`/`aim_pitch`. Position and rotation are derived from them every tick
  rather than replicated, which is what makes prediction exact instead of
  approximate and gives `MatchState` something trivial to serialize.
- `RailsPath` owns the lane geometry. The tilt runs along Z at x = 0; lane A
  rides +Z from x < 0 and lane B rides -Z from x > 0, so each rider keeps the
  tilt on its left and they pass left shoulder to left shoulder. `lateral` is
  measured from the tilt and is always positive, so one set of numbers
  describes both lanes.
- Every number from `docs/DESIGN.md` lives in `resources/tuning/rider.tres` and
  `arena_layout.tres`. Nothing is hardcoded in `Rider`.
- The arena is generated from `ArenaLayout`, with collision, so the tilt is
  real cover for M2's hitscan and moving a number moves the arena.

**Riders wait on the line.** The host names a tick, broadcasts it once
reliably, and every peer starts riding on exactly that tick. Before this the
host — which starts its clock the moment it hosts — had already ridden some
distance by the time a client joined, and that client's first authoritative
state arrived as a jump the length of however long connecting took. It is also
the seed of M3's `ROUND_START`.

**Four netcode faults found by measurement, each with its evidence**

1. **State and input cannot live on the same node.** netfox decides where to
   send input with `root.get_multiplayer_authority()` — the owner of the node
   holding the *state* — and skips the send entirely when that owner is itself.
   So a client that owned its rider owned the state too, concluded it was its
   own authority, and never sent input anywhere. The host integrated that rider
   at a flat gallop for a whole run, finishing at exactly `303.0000` m — zero
   input, to four decimals — while the client rode a different line locally.
   Input now lives on a `RiderInput` child owned by the player; the `Rider`
   stays the host's for its whole life.
   *The M0 spike could not have caught this:* it drove each rider from the peer
   owning it with the same deterministic pattern on both sides, so the two
   processes agreed on position whether or not input ever crossed the wire. The
   M1 check drives the two riders out of phase for exactly that reason.
2. **A client must not predict a rider it has no input for.** Input is sent to
   the host only, so with prediction on for everything a client carried
   *nothing* forward for the opposing rider — inventing a rider galloping
   straight and level while the real one braked and weaved, then snapping it
   back on every state that arrived. Measured as roughly 21 m jumps. Prediction
   is now on only where this peer actually receives the input: the host, and a
   peer's own rider. That is what `docs/DESIGN.md` describes — predict your own
   rider, interpolate the others.
3. **A remote rider's transform has to be refreshed outside `_rollback_tick`.**
   A peer does not simulate a rider it has no input for, so deriving position
   only while simulating left every remote rider frozen at its spawn point
   while its state updated correctly underneath. Riders now re-derive their
   transform after every tick loop, before netfox's interpolator snapshots it.
4. **netfox's `display_offset` applies stale snapshots to a node it never
   simulates.** Set to 6 ticks for the design's ~100 ms interpolation buffer, it
   made a remote rider's `distance` snap *backwards* to a value from 360 ticks
   earlier, then recover — a 65 m excursion. Tracing `distance` against
   `position` separately is what isolated it: the transform always matched the
   state exactly, so the fault was in the replicated state, not the rendering.
   `display_offset` is now 0 and the interpolator does the smoothing. With it
   off, the worst displayed jump across the whole sweep is under a metre.

**Two impairment instruments, and what each is for**
- `DebugLatencyTransport` wraps any transport in-engine. Needs no second
  process and can be switched on from a running game, but it sits *above* ENet:
  a reliable packet dropped there is gone for good, because ENet never learns it
  existed, so its loss figure covers unreliable traffic only (which is where
  state and input ride). Its delay is also quantised to one frame. Impairment is
  send-side only and both ends are configured, which keeps the receive path a
  straight pass-through and avoids having to answer metadata questions about a
  packet not yet handed over — Godot reads `get_packet_peer()` *before* the
  packet.
- `tools/net_sim.py` is a UDP proxy below ENet, taken from the author's nOSS
  project. Loss is real, retransmission is real, and the delay is not quantised.
  This is what to trust when a number has to be exact.

**Verified**
- `tools/ride_check.sh` runs two real processes and compares what each believes.
  Input is zeroed for the last three seconds, which drives lean, weave, speed
  and aim to exact fixed points, so those are compared to 1e-3 — they agree to
  four decimals at every latency. Ridden distance agrees within 0.7 m.
- Latency sweep, all at 5% loss: 0, 40, 80, 150 and 250 ms round trip all pass,
  plus the 80 ms case through the proxy with real loss. Rollback resimulation
  scales with latency as it should (0 ticks at 0 ms, ~12,400 at 250 ms) — the
  deterministic rollback coverage M0 explicitly could not test.
- Ride quality is measured as how far a rider's displayed position moves beyond
  what it could have ridden in that frame, counted over frames rather than
  taken from the single worst one. Worst case across the sweep is 0.2–0.6 m;
  the faults above produced 21 m and 65 m, repeatedly.
- 29 gdUnit4 unit tests over the pure logic: lane geometry (including that both
  riders really do keep the tilt on their left), throttle and brake asymmetry,
  weave and lean limits, the lean/mobility trade, aim clamps, determinism under
  repeated simulation, and `MatchState` round trips — one of which fails if a
  state property is added to `Rider` and not to the snapshot, so host migration
  cannot quietly rot.
- Exports: a full match between two exported Linux builds over an impaired
  link, and a cross-platform match with the Windows export under Wine joining a
  Linux host. Both peers agreed on the lane mapping and the charge tick.
- `tools/run_tests.sh` runs all of it; `tools/check_scripts.gd` compiles every
  script.

**Deviations from `docs/DESIGN.md`, all deliberate**
- **gdUnit4, not GUT**, matching the nOSS project this repo takes its
  conventions from.
- **No ~100 ms interpolation buffer.** netfox's `display_offset` is the
  mechanism for it and is unusable here (fault 4). It is also not needed: the
  measured worst jump at 250 ms is 0.25 m. Revisit if a worse link stutters.
- **`RiderInput` is a new node** not in the plan's file tree, for fault 1.
- **`scripts/net/snapshot.gd` was not written.** netfox's own encoders do the
  delta-compressed wire format; `MatchState` covers the serializable-snapshot
  requirement that host migration depends on.
- **LAN broadcast discovery is not implemented.** Direct IP works. Discovery
  needs a server list to show it, which is the M4 lobby.
- `remote_rider_view.gd` is `rider_view.gd`, because it applies to local riders
  too, and `scripts/arena/` was added for the generated arena.

**Not done in M1, by design**
- No round or pass flow, no turnaround, no progressive separation: riders start
  at the pass-1 distance of 500 m, ride, and run out of lane. `R` puts them
  back. That is M3.
- No rifle, scope or hitscan (M2); aim is replicated and clamped, ready for it.
- No HUD (M4) — the on-screen overlay reports netcode, not what a player would
  fight with. No lobby, so hosting and joining are keys and command-line flags.

## 0.1.0 — M0: setup (2026-11-05)

Milestone M0 complete: an empty scene exports and runs on Linux and Windows.

**Engine**
- Godot 4.7.2-stable pinned in `.tools/godot/` in self-contained mode, verified
  against the published SHA512 sums. Nothing installed system-wide.
- `tools/setup_dev.sh` reproduces the toolchain on a fresh checkout;
  `tools/godot.sh` runs the pinned engine; `tools/export.sh` builds both targets.

**Renderer decision — locked: Mobile**
- `renderer/rendering_method="mobile"`, MSAA 2x, 60 Hz physics tick.
- Verified live, not just configured: both the editor run and the exported
  builds report `Vulkan 1.4.351 - Forward Mobile`.
- Locked now because `docs/DESIGN.md` calls migrating renderers after shaders
  are written expensive, and the scope overlay and camo shaders are coming.

**netfox spike — passed, netfox is in**
- netfox 1.35.3 (GDScript only, no native code) works on Godot 4.7.2.
- `tools/netfox_spike.sh` runs a server and a client as two real processes over
  ENet and compares what each ended up believing. Clock sync completes, RTT is
  measured (~7-9 ms on loopback), input crosses the wire, state replicates, and
  both peers agree on both riders' positions to four decimals.
- So the fallback plan in `docs/DESIGN.md` (hand-roll the tick loop) is not needed.

**Two findings from the spike that change how M1 must be written**
- Godot 4.7's `ENetMultiplayerPeer` assigns **random** peer ids, not 2, 3, 4.
  Anything mapping a player or rider to a peer must do it dynamically.
- netfox syncs its clock over RPC, so `NetworkTime.start()` must not be called
  until the connection is actually established. Calling it in `_ready()` leaves
  a client awaiting an initial sync that never arrives, with no error after the
  first dropped RPC.

**Project**
- netfox autoloads declared explicitly in `project.godot` rather than left to the
  editor plugin to register, so a fresh checkout is reproducible and headless
  imports are clean.
- `netfox/events/enabled=false`: netfox's `NetworkEvents` auto-starts
  `NetworkTime` on connect, which double-starts it. We drive the net lifecycle
  ourselves, per the `NetTransport` seam in `docs/DESIGN.md`.
- Boot scene reports version, renderer, GPU, platform and tick rate, so "it
  runs" is a checkable claim on every target.

**Verified**
- Linux export: runs headless and windowed on GPU.
- Windows export: runs under Wine in a throwaway prefix, reports
  `Platform: Windows` on the Mobile renderer.
- netfox spike: 3 consecutive passes.

**Not done in M0, by design**
- Deterministic rollback coverage. Resimulation only happens when input arrives
  too late to apply in time, which over loopback often does not happen (seen in
  2 of 3 runs, 3-57 ticks). Forcing it needs `DebugLatencyTransport`, which
  `docs/DESIGN.md` schedules for M1.
