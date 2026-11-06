# Changes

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
