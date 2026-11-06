# Changes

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
