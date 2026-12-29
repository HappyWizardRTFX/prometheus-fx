# Prometheus FX (PFX) — Technical Architecture & Code-Level Reference for AI / LLM Analysis

> **Purpose of this document:** This is an authoritative, code-verified technical handbook designed for both **AI / LLM assistants** analyzing Prometheus FX and **human engineers** who want to understand every subsystem under the hood without reading all ~210,000 lines of Luau (`839` source files, generated image data included). Every attribute name, tag, formula, timing constant, state machine, and file path below is verified directly against **BuildId `ff8fb24953e5`** (`Prometheus FX 1.2.1`, bundled Runtime **`v33`**, Public API **`v4`**).

---

## 1. System Architecture & Source Map

Prometheus FX is built with Rojo (`plugin.project.json`) into a single self-contained `Model` (`PrometheusFX`) containing three cleanly separated layers:

```text
src/
├── shared/                     # Pure Luau math, types, compilers & identity (zero Roblox Engine/UI service calls)
│   ├── ProductIdentity.luau    # Canonical names, attributes, tags, storage keys, product version ("1.2.1"), runtime version (33)
│   ├── PropertyDefinitions.luau# Size, Transparency, Squash, Color, Brightness policies & tolerances
│   ├── Types.luau              # Curve document, Key, Channel, Interpolation, Tangent types
│   ├── ValueRange.luau         # Analytic range/bounds enforcement & contact intervals
│   ├── curves/                 # Weighted cubic Bezier math (ScalarCurve, CurvePolynomials, TangentWeights, ColorGradient)
│   └── compile/                # BackendCompiler -> NativeNumberSequence / NativeColorSequence (<= 20 keys), BoundedProof
├── runtime/                    # Zero-dependency client playback runtime ("PFX" v33 / API v4), bundled & installable into games
│   ├── init.luau               # Public API v4: PFX.start / play / spawn / stop / shutdown + AutoPlay watcher
│   ├── AutoPlay.client.luau    # LocalScript bootstrap installed into StarterPlayerScripts ("PFXAutoPlay")
│   ├── Schema.luau             # Authoritative v2 schedule schema + legacy v1 compatibility + tag/attribute ownership
│   ├── ScheduleText.luau       # Canonical compact human-readable parser & encoder for PFXSchedule
│   ├── Schedule.luau           # Stateless deterministic PRNG, Fixed/Between/Either sampling, Hold slots, O(1) live reconfigureV2
│   ├── Player.luau             # Single-Heartbeat orchestrator, RateLease, LifetimeLease dual-cohort Either arbitration, sameTracksV2
│   ├── RateLease.luau          # Safe native ParticleEmitter.Rate / Enabled borrowing & authored restoration
│   ├── LifetimeLease.luau      # Safe native ParticleEmitter.Lifetime borrowing for Lifetime Either cohorts
│   ├── Spawn.luau              # Owned carrier copies for PFX.spawn(template, CFrame | Instance)
│   ├── FrameClock.luau         # Shared RenderStepped/Heartbeat frame counter for Lifetime Either fences
│   ├── EditorState.luau        # Authoring-only key stripping & Studio recovery markers
│   └── EditorRecovery.luau     # Recovers Studio preview/Solo markers when entering Play
└── plugin/                     # Roblox Studio editor plugin
    ├── init.server.luau        # Plugin toolbar & DockWidgetPluginGui entry
    ├── App.luau                # ~160 lines: creates the shared context, then calls the parts in order
    ├── mount/                  # The parts of the app, one job each (see 1.1)
    ├── editor/                 # Pure editor models (EditorSession, Preferences v20, FitAccuracy, MouseGestures v7, ShortcutNames, ThemeTint, ValueLadder, Arithmetic, RailLayout, CommandRegistry, UnicodeNFC/CaseFold)
    ├── studio/                 # Roblox Studio integration (DocumentStore, AutoGameScript, RuntimeInstaller, SpawnBinding, SpawnModel, SpawnPreview, TemporaryEmitter, GroupAuthoring, GroupEmitterEdit, GroupDifferences, EmitterIsolation, TextureDragData, TextureImport, EffectPresetStorage)
    └── ui/                     # Native Roblox UI views (GraphView, ColorView, SpawnView, EmitterTrackRow, TimelineStrip, TextureView, TextureChannels, GroupPreviewCard, GroupEmitterFields, CreateEffectMenu, RingMenuView, PathsPopover, SettingsView, SettingsSearch, SmallModules, Tooltip, EmptyField, ThemeRegistry, ValueField, ExampleRaster, IconMasks)
```

### 1.1 How the App and the Large Views Are Divided (1.2.0)
Until 1.1.0 `App.luau` was one 7,045-line function. Now a large unit is a **facade** plus a folder of parts:

| Facade | Parts | Shared state |
| --- | --- | --- |
| `plugin/App.luau` | `plugin/mount/*` (`Window`, `Layout`, `Rail`, `Editors`, `CurveControls`, `EmitterEditor`, `TextureEditor`, `GroupEditing`, `SoloControls`, `Creation`, `Preview`, `Projection`, `KeyRouting`, `SettingsWindow`, `Lifecycle`, ...) | `mount/Context.luau` |
| `studio/EmitterIsolation.luau` | `studio/isolation/*` | `isolation/Context.luau` |
| `studio/SpawnPreview.luau` | `studio/spawnpreview/*` | methods on one object, typed in `Contract.luau` |
| `studio/SpawnBinding.luau` | `studio/spawnbinding/*` | methods on one object, typed in `Contract.luau` |
| `studio/TextureImport.luau` | `studio/textureimport/*` | `textureimport/Context.luau` |
| `ui/ColorPresetShelf.luau` | `ui/shelf/*` | `shelf/Context.luau` |

- A facade keeps the public functions of 1.1.0, so callers did not change.
- `Context.new(ports)` clones the received ports. Each part adds the fields that later parts need, in the order in which the facade calls them. That order is part of the contract.
- A field that changes while the panel is open is read from the context when it is needed. A copy in a local variable would go stale.

**Hard architectural invariants:**
1. `src/shared/` never imports Roblox Engine or Studio services (`game:GetService`, `Instance.new`, GUI types).
2. `src/runtime/` never imports plugin/editor/UI code and never calls `HttpService` network methods (`RequestAsync`/`GetAsync`/`PostAsync`) or `StudioService`.
3. Every visual icon (`IconMasks.luau` — `900` pre-rendered masks across `139` glyphs, including `Search` at sizes `[14, 15, 16, 20, 24, 28, 30, 32, 48, 60]`) and settings help illustration (`RasterPayloads/`) is embedded locally via Zstd + Base64 RGBA masks rendered to `EditableImage` — zero external image/CDN fetches at runtime.
4. Creator Store compliance: zero `require(assetId)`, `loadstring`, `InsertService:LoadAsset`, `AssetService:LoadAssetAsync`, `game:GetObjects`, `LinkedSource`, `getfenv`/`setfenv`, custom LuaVMs, obfuscation, or unauthorized `HttpService` network calls.

---

## 2. Emitter Scheduler, Multi-Stream, Bursts & Randomization (`Fixed` / `Between` / `Either`)

This is the core runtime engine (`src/runtime/Schema.luau`, `Schedule.luau`, `ScheduleText.luau`, `Player.luau`).

### 2.1 Track Capacity & Timing Modes
A single `ParticleEmitter` can run simultaneously:
- **Up to 8 independent Streams** (`Stream 1` in `config.stream` + `Stream 2..8` in `config.moreStreams`, `Schema.maxStreams = 8`).
- **Up to 8 independent Bursts** (`Burst 1..8` in `config.bursts`).
- **Stream timing modes:**
  - `Forever` — active from `start` indefinitely.
  - `Once` — active on `[start, start + forTime)`.
  - `Repeat` — alternating `on` seconds active and `pause` seconds off (`period = on + pause`), repeating either `times` cycles (`endless == false`) or infinitely (`endless == true`).
- **Burst timing modes:**
  - `Once` — fires once at `start`.
  - `Repeat` — fires `times` times at `start + k * every` (`k = 0 .. times-1`).
  - `Forever` — fires at `start + k * every` indefinitely.
- **End behavior (`onFinish`):**
  - `"Complete"` (UI: **Fade out**) — stops emitting when all tracks finish and lets existing particles live out their remaining `Lifetime` (`run.tail`).
  - `"Kill"` (UI: **Vanish**) — when `vanishAt` is reached (checked with `Schedule.beforeDeadline(t, d)` using `|d| * 2^-50` float tolerance so exact-boundary events are excluded), emits nothing further and invokes `emitter:Clear()` immediately.

### 2.2 Value Types: How `Fixed`, `Between`, and `Either` Work Under the Hood
Every numeric rate/count parameter uses `Schema.Value`:
- **`Fixed` (`{ kind = "Fixed", a }`):** Constant scalar `a`.
- **`Between` (`{ kind = "Between", min, max, flip? }`):** Uniform random sample in `[min, max]`:
  - Continuous (Stream rate): `min + u * (max - min)`
  - Discrete integer (Burst count): `min + math.floor(u * (max - min + 1))` (inclusive of both endpoints)
  - `flip` preserves user-entered reversed UI order (`max..min`) without breaking math.
- **`Either` (`{ kind = "Either", a, b, pick }`):** Discrete two-value weighted Bernoulli choice where `pick` is the percentage chance `[0..100]` of picking `a` (and `100 - pick`% for `b`):
  - If `pick >= 100` → always `a`; if `pick <= 0` → always `b`; otherwise `u < pick / 100 ? a : b`.
  - A `0` branch (`Either 0 or 50`) legitimately pauses emission during slots that draw `0`; the engine never substitutes a synthetic floor rate.
  - **Numeric range typing (`ValueField.luau`):** Typing `min~max` into a numeric field while the value is already in `Either` mode preserves `Either` and updates `{ kind = "Either", a = bounds.min, b = bounds.max, pick = v.pick }` instead of silently converting it to `Between`.

### 2.3 Deterministic Stateless PRNG (Frame-Rate & Partition Invariant)
`Schedule.luau` does **not** consume from a mutable sequential RNG stream. Instead, every draw is a pure hash of `(seed, cycle, slot, channel)`:
```luau
local function mix(n: number): number
    n = bit32.bxor(n, bit32.rshift(n, 16))
    n = bit32.band(n * 1664525 + 1013904223, 0xffffffff)
    return bit32.bxor(n, bit32.rshift(n, 13))
end
-- Cycle draw: mix(bxor(mix(bxor(seed % 2^32, cycle % 2^32)), channel)) / 2^32
-- Slot draw:  mix(bxor(cycleSeed, lrotate(index % 2^32, 11), channel)) / 2^32
```
- **Why this matters:** Splitting `dt` into 30 fps, 60 fps, or 240 fps produces the **exact same** sampled rates and burst counts at every timestamp.
- Extra streams (`Stream 2..8`) run as independent sub-`TrackState`s seeded deterministically with `(seed or 0) + i * 7919` (`i = 1..7`), and their rates sum additively.

### 2.4 Continuous Stream `Hold` ("New pick every X s") & Fractional Carry
For any variable Stream (`Between` or `Either`), `track.hold` (default `0.25 s`) defines fixed time slots inside each active phase (`slotAt()`):
1. Within an active phase starting at `phaseStart`, slot index is `index = math.max(0, math.floor((time - phaseStart) / hold + 1e-9))`.
2. Each `(cycle, index)` pair samples its rate once via `Schedule.sampleSlot(seed, cycle, index, channel)` and holds that rate constant for `[phaseStart + index * hold, min(phaseStart + (index+1) * hold, phaseEnd))`.
3. Emission integrates `total = state.fraction + rate * dt_piece`, emits `math.floor(total + 1e-10)` particles, and carries the fractional remainder `state.fraction = math.max(0, total - emitted)` into the next frame — even across zero-rate slots and pauses.
4. **Hitch protection (`0.25 s` live window):** On a lag spike (e.g., 10 s hitch), events/streams older than `now - 0.25 s` are **not** burst-stormed onto screen. `retainExpiredEdges()` preserves only the fractional phase carry from the partial expired edge slots, then integrates only the live `[now - 0.25, now]` window.

### 2.5 Native `RateLease` Fast-Path vs Software `Emit()`
`Player.luau` chooses the lowest-overhead emission backend automatically (`manualRate(config)`):
- **Native Fast-Path (`RateLease`):** Used when there is **1 Stream**, `stream.rate.kind == "Fixed"`, no extra streams (`moreStreams == nil`), and the client is running (`nativeRate = true`). `RateLease` temporarily borrows `emitter.Rate` and `emitter.Enabled` during active windows and lets Roblox's C++ engine emit smoothly without per-frame `:Emit()` calls, restoring the exact authored `Rate`/`Enabled` on `Complete`/`Kill`/destruction (while detecting and respecting external script writes).
- **Software Integration Path (`emitter:Emit(n)`):** Automatically used whenever `stream.rate.kind ~= "Fixed"` (`Between`/`Either`) OR `#moreStreams > 0` (`Stream 2..8` have independent on/off/hold windows that one native `Rate` cannot represent). On `Player:reconfigure()`, switching live between `Fixed` and `Between`/`Either` or adding `Stream 2` updates or clears the native `RateLease` in place **without resetting the elapsed clock**.

### 2.6 Particle Lifetime `Either` — Dual-Cohort Frame-Fenced Arbitration
Roblox's `ParticleEmitter.Lifetime` is a single `NumberRange(min, max)` property — it natively supports `Fixed` (`NumberRange.new(x)`) and `Between` (`NumberRange.new(min, max)`), **not** two disjoint values (`life 0.5 or 4.0 (75%)`). Prometheus FX implements `Either` lifetime natively on top of `LifetimeLease` + `FrameClock` (`Player.luau:emitSplit`):
1. **For Bursts:** A burst of `N` particles is split into two exact cohorts:
   - `nA = floor(N * pick / 100)`, plus `+1` if `Schedule.sample(seed, cycle, 100*index + 4) < fractionalPart`.
   - `nB = N - nA`.
   - Cohort `A` (or whichever matches the current frame's fenced `Lifetime`) emits immediately on frame `F` with `Lifetime = NumberRange.new(a)`.
   - The opposing cohort is queued in `run.lifePending` (`due = frame + 1`, cap **256** events, tagged with explicit `side = "a" | "b"`) and emitted on the **very next Heartbeat** (`F + 1`) after flipping `Lifetime = NumberRange.new(b)` — guaranteeing Roblox never smears two different lifetimes within one frame fence.
2. **For Streams (Feedback-Corrected Mixture):** On each free Heartbeat frame, `Player` chooses `a` vs `b` with feedback-corrected probability:
   `p = clamp(target + (target * mix.weight - mix.a) / quantum, 0, 1)`
   where `mix.weight` and `mix.a` track actual emitted particle weights (scaled by `TimeScale`), so long-run particle ratios converge tightly to `pick%` even when Burst fences temporarily force a frame to one side. If burst fences force > `±15%` sustained drift beyond the service threshold, `Player` records the error in `self.lastFailure` and cleanly stops the run instead of silently mis-emitting.
3. **Safe Restoration & Preview Copy Protection:**
   - `LifetimeLease` keeps `Rate = 0` until all owned cohorts clear or expire before restoring the original authored `emitter.Lifetime`.
   - In Studio previews (`src/plugin/studio/TemporaryEmitter.luau`), when a temporary copy is created without an explicit lifetime override (`override == nil`), `"Lifetime"` is excluded from the live `source → copy` property mirror allowlist so edits on the source emitter never clobber `LifetimeLease`'s fenced `NumberRange` on the copy.

### 2.7 Live Reconfiguration (`v33`), Mode Transitions & Instant-Play Auto-Install
Runtime **`v33`** and Studio's preview/installer layer enforce six strict invariants verified in both Roblox `Immediate` and `Deferred` signal modes:
1. **O(1) Fractional Carry Preservation (`Schedule.reconfigureV2`):** When a playing schedule is reconfigured at `now > 0` (including unrelated Burst edits or continuous Stream rate drags), `Schedule.reconfigureV2` snapshots `oldFraction = max(0, state.fraction - floor(state.fraction))` and every `oldExtras[i].fraction` for `Stream 2..8`, catches the fresh `TrackState` up to `now`, and restores the fractional carry onto every active, non-done, non-cleared stream. Partial emission progress is never discarded by `retainExpiredEdges`, without introducing unbounded history replay.
2. **Zero-Time (`t == 0`) Started-Event Consumption (`Schedule.reconfigureV2`):** When reconfigured at `now == 0` immediately after `step(0)` (for example, editing Burst Count or a neighboring Stream between the two Heartbeat frames of a `Lifetime Either` Burst), `Schedule.reconfigureV2` inspects `oldBursts[i]` (`done` or `cycle > 0`) and `oldStreamActiveAtZero` (plus `oldExtras[i]` for `Stream 2..8`) and marks already-started `t == 0` bursts and streams as consumed while leaving newly added bursts at `t == 0` eligible to fire. Result: zero double-fires and zero lost second phases.
3. **Track-Invariant Fast-Path & Side-Pinned `lifePending` Remapping (`Player.reconfigure`):** `sameTracksV2(track.config, nextConfig)` checks deep equality of `onFinish`, `vanishAt`, `stream`, `moreStreams`, and `bursts`. If only `lifeEither` changed, `Player.reconfigure` replaces `track.config` in place without rebuilding `TrackState`. Whenever `lifeEither` (`a`, `b`, or `pick`) changes while `run.lifePending` holds a queued second-frame cohort, `Player` resets `run.lifeMix` / `run.lifeSampleEpoch` and remaps `pending.value` strictly by `pending.events[1].side` (`"a"` → `NumberRange.new(nextLife.a)`, `"b"` → `NumberRange.new(nextLife.b)`) — preventing side swaps even when `nextLife.b == oldLife.a` or `A`/`B` are reversed, while keeping the `< 256` event service limit intact.
4. **Playable-Stream & Draining→Endless Recovery (`SpawnPreview.luau`):**
   - `streamReachesPositiveRate(stream, cutoff)` evaluates whether any stream (`Stream 1..8`) has a reachable positive rate before `vanishAt`: `Fixed` (`a > 0`), `Between` (`max(min, max) > 0`), `Either` (`(a > 0 and pick > 0) or (b > 0 and pick < 100)`).
   - `Preview.update` tracks `self.playableStream`; if a controlled `0`-rate stream becomes playable (`becamePlayableStream`), preview starts cleanly without requiring manual re-emit.
   - `Preview._followEndless` restarts a member when a draining finite run (e.g. `Stream -> Both -> Burst -> Stream` with Loop off) transitions back to an endless stream with `hasPlayableStream == true`, eliminating permanent `"Draining"` stalls.
5. **Same-Frame Game Script Auto-Install (`AutoGameScript.luau`):**
   - Queries `installer:displayStatus()` (accurately surfacing `"Permission"` when Script Injection is denied instead of silently looping).
   - Inside `ChangeHistoryService.OnRecordingFinished`, scans `CollectionService:GetTagged` (`PFXAutoPlay` / `RTFXAutoPlay`) directly when `next(required) == nil` (bypassing Deferred signal delivery lag).
   - When `urgentMissing` (`next(required) ~= nil and displayStatus() == "Missing"`), installs immediately or via same-frame `task.defer` (with `0.05 s` fallback instead of the old `1 s` debounce), ensuring even `0 ms` Play right after enabling `Either` finds `ReplicatedStorage.PFX` (`v33`) ready on both server and client.
   - The start after the panel opens is deferred, and it reads `preferences.autoGameScript` again before it runs (`mount/Runtime.luau`).
6. **A `Vanish` moved into the past still clears (`v33`, `Schedule.reconfigureV2` + `Player.reconfigure`):**
   - A reconfigure builds a fresh `TrackState` and catches it up to `now`. When the new `vanishAt <= now`, that catch-up consumes the clear itself, so up to `v32` nobody called `emitter:Clear()`. `v33` compares `state.cleared` before the edit with `fresh.cleared` after it. If the clear happened only during the catch-up, it resets `fresh.cleared = false`, so the next step of the run reports `clear = true` once.
   - The clear also moves the clock back to `vanishAt`. `v33` restores `fresh.time`, `fresh.cursor` (and `fresh.ownTime` when there are extra Streams) to `now`, so a second edit before the next step starts from the real time.
   - After the last emission the run is `stopped` but may still wait for `Vanish` (`track.killAt ~= nil and not track.cleared`). `Player.reconfigure` accepts an edit in that state only when `sameEmissionV2(old, new)` holds: Streams and Bursts are equal and only `onFinish` / `vanishAt` differ. Otherwise it returns `false` and the caller restarts the run.
   - `sameTracksV2` is now `onFinish` + `vanishAt` + `sameEmissionV2`.

### 2.8 Global Budget, `TimeScale`, and Public Runtime API v4
- **Global Heartbeat & Budget:** `Player` connects one `RunService.Heartbeat` only while runs/works are active (`0` idle connections). Each step rotates a fair cursor (`processingOffset`) across active runs with `processingBudget = 1024` transitions/frame (`<= 64` per individual schedule call).
- **`TimeScale`:** `dt` is scaled by `emitter.TimeScale`; at `TimeScale == 0`, timers, stream slots, and `Vanish` deadlines freeze cleanly.
- **Public API v4 (`ReplicatedStorage.PFX`, `src/runtime/init.luau`):**
  - `PFX.start()` — starts `AutoPlay` watching `CollectionService` tags `PFXAutoPlay` (and legacy `RTFXAutoPlay`), `PFXTimedStream`, `PFXBurst`, plus `AncestryChanged`, `Enabled`, and schedule attribute changes. Invoked automatically by `StarterPlayerScripts.PFXAutoPlay`.
  - `PFX.play(target: Instance, options?: { seed: number? }): Handle` — plays a `ParticleEmitter` or all descendant emitters in a container. Returns a group `Handle` (`stop("Complete" | "Kill")`, `isPlaying()`, `finished` signal, `emissionFinished` signal, `instance`).
  - `PFX.spawn(template: Instance, at: CFrame | Instance, options?: { seed: number? }): Handle` — clones `template` into an owned temporary carrier (following moving `Attachment`s or `BasePart`s without reparenting parts into `Attachment`s, wrapping emitters under `Terrain` cleanly), plays it, preserves frozen native tails, and destroys the copy once complete/killed.
  - `PFX.stop(target: Instance | Handle, mode?: "Complete" | "Kill")`
  - `PFX.shutdown()` — disconnects all listeners and restores every active lease cleanly.

### 2.9 Canonical `PFXSchedule` Text Format & Scene Attributes / Tags
Schedules serialize into one readable string attribute (`PFXSchedule`, `ScheduleText.luau`):
```text
stream 13/s; stream 20..40/s hold 0.5s at 0.2s on 1s off 0.5s forever; burst 10 or 30 (75%) at 0.5s every 2s x3; life 0.4 or 2.5 (80%); end vanish 5s
```
| Attribute / Tag | Owner | Purpose |
| --- | --- | --- |
| `PFXSchedule` (string) | Runtime v2 | Canonical multi-stream, burst, lifetime-either & end-mode schedule string |
| `PFXStream2Times`..`PFXStream8Times` | Runtime v2 | Preserves remembered repeat count on Streams 2..8 while `endless == true` |
| `PFXStreamExtra`, `PFXStream[2-8]*`, `PFXBurst[1-8]*`, `PFXRate*`, `PFXLifeEither`, `PFXOnFinish`, `PFXVanishAt` | Runtime v2 | Structured v2 attribute fields (also supported alongside `PFXSchedule`) |
| `PFXAutoPlay` / `PFXTimedStream` / `PFXBurst` (tags) | Runtime v2 | AutoPlay opt-in and portable timed-stream / burst classification (`EmitDuration`, `EmitCount`, `EmitDelay` compatible) |
| `PFX_Size_v1`, `PFX_Transparency_v1`, `PFX_Squash_v1`, `PFX_Color_v1` | Curves | Compressed v5 authored curve metadata (weighted cubic tangents, envelopes, IDs) |
| `PFXBrightnessCurve`, `PFX_BrightnessPayload_v1` | Color | HDR Brightness curve & lighting payload |
| `PFX_Muted` | Isolation | Solo/mute marker recording original authored `Enabled` for crash-safe restoration |
| `PFXTemporaryPreview` | Preview | Marks disposable Studio preview/lifetime clones so Studio recovery & Play cleanup never leak them |
| `PFXRuntimePackage`, `PFXRuntimeVersion`, `PFXRuntimeSourceHash` | Installer | Runtime bundle ownership, version (`33`), and source integrity digest |

---

## 3. Curves & Envelope Engine (`Size`, `Transparency`, `Squash`)

Source: `src/shared/curves/`, `src/shared/compile/`, `src/plugin/editor/EditorSession.luau`, `src/plugin/editor/FitAccuracy.luau`, `src/plugin/ui/GraphView.luau`.

- **Authoring Model:** Up to **256 authored keys** per curve (`maxDocumentBytes = 65536`), normalized particle-age domain `[0, 1]`. Each key has `id` (GUID), `t`, `value`, `interpolation` (`Linear` | `Cubic` | `Constant`), `tangent` (`Auto` | `User` | `Broken`), `inSlope`, `outSlope`, and Bezier time weights `inWeight`, `outWeight` (default `1/3`, producing Hermite cubics; clamped to preserve strictly monotone time inversion).
- **Analytic Native Compiler (`BackendCompiler` → `NativeNumberSequence`):**
  - Compiles authored weighted cubic + paired Envelope curves to **≤ 20 native `NumberSequenceKeypoint`s** while modeling Roblox's **float32** storage quantization and subnormal behavior.
  - Proves error analytically via polynomial extrema (`CurvePolynomials`, `BoundedProof`) rather than relying only on dense uniform sampling, so narrow spikes between grid points are never missed.
  - **`FitAccuracy` tolerances** (`FitAccuracy.luau`) multiply base `absoluteTolerance` (`Size`/`Squash`: `0.01`, `Transparency`: `0.001`, `Color`/`Brightness`: `0.005`) and `relativeTolerance` (`0.005` scalar, `0` color):
    - `Loose`: **`5×`** base tolerance (fewer native points)
    - `Normal`: **`1×`** base tolerance
    - `Precise`: **`0.2×`** base tolerance (tighter curve fit)
    - `Custom`: clamped to `[0.1× base, 10× base]` with `relative = 0`.
  - Settings displays live compiled point counts (`Loose: X pts · Normal: Y pts · Precise: Z pts`) for the active curve.
- **Envelope Channel:** Virtual zero until edited; paired with Value keys by GUID so reordering/crossing keys keeps each key's Envelope attached. Clamps positive cubic Envelope extrema to nonnegative lower bounds and respects property limits (`Transparency` in `[0, 1]`, `Size >= 0`, `Squash` signed unbounded).
- **Viewport, Edge Behavior & Handles (`GraphView.luau`):**
  - `edgeBehavior`: **`Grow`** (smoothly extends vertical bounds while dragging past top/bottom, staging `pendingBounds` while `s.constraintWork ~= nil` so coalesced pointer positions never jitter), **`Free`** (allows dragging off-canvas), or **`Stop`** (clamps to visible bounds with `Bump` contact highlight). Optional `Refit on release` re-frames after drag end.
  - **Off-canvas Envelope whiskers & Tangent handles:** When an Envelope whisker leaves the visible plot, its handle stays pinned (`-2 px` clamp) at the plot edge and remains draggable without losing selection. When a steep off-screen Tangent handle is pulled back, `GraphView` wraps displaced angular delta into `[-π, π]`, smoothly decays offset via `turn / (1 + delta.Magnitude / 24)`, and guards against crossing vertical (`0.55 px` margin) so handles never snap/flip 180°–360°.
  - **Dual-axis Snap:** Time snaps to `snapStep` (default `0.05`); Value simultaneously snaps to a dynamic `1-2-5` step (`Graph.valueStep`) scaled to the visible Y span (e.g., `0.05` on `0..1`, `0.5` on `0..10`).
  - **Precision Entry & Value Ladder:** Numeric fields (`Arithmetic.luau`) support bounded arithmetic (`+`, `-`, `*`, `/`, `^`, unary `-`, relative expressions like `*2` or `+0.25`, `x` variable in group edits) without `loadstring`. Holding **MMB** opens the centered Houdini-style `ValueLadder` (`0.001` .. `100` step rows) and invokes `Tooltip.suppress` while active.

---

## 4. Color Gradients & HDR Brightness

Source: `src/shared/compile/NativeColorSequence.luau`, `src/plugin/editor/ColorChroma.luau`, `src/plugin/ui/ColorView.luau`, `src/plugin/studio/ColorLighting.luau`.

- **Native Compilation:** Compiles arbitrary multi-stop RGB gradients (including zero-gap hard color steps) to ≤ 20 `ColorSequenceKeypoint`s while accounting for float32 time quantization so hard-step pairs never smear.
- **Per-Stop Hue & Saturation Memory (`ColorChroma`):** Keyed per `(documentId, keyId)`. Dragging a stop's Brightness down to pure black (`V = 0`) or up to pure white (`S = 0`) remembers its original Hue and Saturation so dragging back restores the original color (e.g., pink → black → dark pink, instead of gray). Explicitly picking a neutral color via picker/Hex/preset resets that stop's memory; replacing a preset clears old document memory (`forgetDocument`).
- **Multi-Stop Interaction:** `Shift+LMB` and `Ctrl+LMB` multi-select stops; `Ctrl+RMB` (`deleteSelectedKeys`) bulk-deletes selected stops (preserving at least 1 stop); clicking empty ramp or empty inspector space clears selection (with interactive-control hit guard so `DeleteStop` and inputs remain clickable); `MMB` on gradient presets hides them immediately; proportion resize (`Ctrl+LMB` drag) and Saved Colors deletions record native Studio Undo waypoints scoped to the owning window.
- **Gradient Shelf & Provisional Settings Reads (`SettingsRead.luau`, `ColorPresetStore.luau`, `ui/shelf/SavedGradients.luau`):**
  - `Plugin:GetSetting` has no way to tell "never saved" from "not available yet": both are `nil`. A full `SettingsRead.get` therefore accepts absence only after **3** clean `nil` reads, `0.015 s` apart, and never once a value was seen for that key.
  - Opening Color uses a **quick** read (one attempt). If it returns `nil`, the shelf opens with an empty provisional list and `unsureRecords = true`, and `SavedGradients.confirm` repeats the full read in the background. This is why the first opening does not wait.
  - A provisional list is never written. Every library change reads the stored library in full first (`mutate` → `load`).
  - The legacy library (`gradients.legacy`) is read only after the current key is known to be absent.
  - `Tiles.rebuild` stores the saved gradients that it drew in `drawnSaved`. After the full read the shelf redraws only if the open tab would show something else, and only while it is idle: no save in progress, no pointer gesture, no tab name being typed, no reset question and no Undo message. A redraw replaces every tile and increases `generation`, which cancels all of those.
- **HDR Brightness & Lighting:** Toggle between `Color` gradient and `Brightness` curve (`0..10000` HDR) plus live `LightInfluence` and `LightEmission` sliders (`ColorLighting`).

---

## 5. Texture Inspector, RGBA Channels & Flipbooks

Source: `src/plugin/ui/TextureView.luau`, `src/plugin/ui/TextureChannels.luau`, `src/plugin/ui/TextureChannelPixels.luau`, `src/plugin/studio/TextureDragData.luau`, `src/plugin/studio/TextureImport.luau`.

- **RGBA Channel Preview & Universal Alpha Fallback:**
  - When `AssetService:CreateEditableImageAsync` can read the texture (≤ 1024×1024, owned or `From Disk`), `TextureChannelPixels` performs exact per-pixel RGBA8 extraction (`R`, `G`, `B`, `A`, or any combination).
  - When Roblox refuses pixel readback (e.g., built-in `.dds` assets like `sparkles_main.dds` or unowned Creator Store assets), `TextureChannels` automatically activates **Hardware Fallback** without losing playback or zoom:
    - Single/combined RGB channels tint the native `ImageLabel` via `ImageColor3 = ThemeTokens.channelTint[mask]`.
    - Pure **Alpha (`A`)** renders an **inverted alpha silhouette** (`ImageColor3 = #000000` over opaque `ThemeTokens.channelAlphaBacking = #FFFFFF` backing, showing `"Inverted alpha: black = opaque, white = clear"`).
- **Flipbooks:** Detects `FlipbookLayout` (`Grid2x2`, `Grid4x4`, `Grid8x8`, `Custom` with `FlipbookSizeX/Y`), animates frames in real time at `FlipbookFramerate`, and syncs frame preview with the Emitter life strip when enabled.
- **Background Toggle & Empty Canvas Persistence (`TextureView.luau`):** The `preferBlack` dark-canvas toggle is stored independently of the empty-state overlay (`checker.Visible = empty.Visible or not preferBlack`), so clearing selection always shows Texture's real checkerboard behind the `Select an emitter` card and re-selecting an emitter restores the user's dark or checkerboard preference cleanly.
- **From Disk, Recent, Gallery & Explorer Drop:**
  - **Limits & messages (`textureimport/Opening.luau`):** `16` files and `64 MiB` in total (`TextureGalleryStorage.maximumEntries` / `maximumBytes`). Every refused file is collected with its own reason (unsupported type; empty, unreadable or above 64 MiB; no room left) and the status names the first one.
  - **Selecting several images (`textureimport/Selecting.luau`, `Interface.luau`, `Removing.luau`):** the state is a set `selection`, an `anchor` for ranges and `selected`, the last chosen image. A click selects one image, `Shift+click` selects the row from the anchor, `Ctrl+click` adds or removes one. Preview, **Try on** and **Remove** act on `selected` only. Every transition keeps all three fields synchronized (`1.2.1`): `Interface.deselect` (picking Recent or typing a Texture ID) clears `selected = nil`, `anchor = nil`, and `table.clear(selection)`; `Interface.setContext` (matching a Try-on texture on emitter switch-back) and `Removing.applyRestoreEntry` (when `reselect == true`) reset `selected, anchor, selection` together to `{ [entry.id] = true }`; and `Removing.remove` clears `selection[id] = nil` and updates `anchor = selected` when `anchor == id`.
  - **Upload queue (`textureimport/Uploading.luau`):** `createAsset` (send the bytes) and `applyToEmitter` (write the texture) are separate steps that one image and several images share. `uploadSeveral` sends the selected images without an ID one at a time, the last chosen one first, and only that one is applied to the emitter. If it already has an ID, it is applied without sending. A failed image does not stop the others. A refused permission or a rate limit stops the queue, and the images that are left stay selected. An image that Roblox created but that is not accessible yet keeps its asset ID, so the next **Upload** checks it again instead of creating a second asset. In `1.2.1`, `applyToEmitter` guards `images.updateRecord(entry, id, nil, entry.flipbook)` with `if not entry.assetId then` so a failed apply on an already-uploaded last selection never overwrites its persisted `assetId` on disk and reports `"Could not apply to emitter. " .. (issue or "Click Use on emitter to try again.")`.
  - **Upload permission (`textureimport/Uploading.luau`, `ui/texture/Upload.luau`):** Studio raises an error, not a result, when a plugin may not upload yet. That error opens a card that names the permission and offers a retry (`Helpers.PERMISSION_BLOCKED` for local `.rbxm` installs, `PERMISSION_ASKED` for Creator Store Asset Creation prompts). In `1.2.1`, `describeSeveral` returns `PERMISSION_ASKED` directly when `uploaded == 0` (matching `Helpers.PERMISSION_BLOCKED`) so the instruction is never prefixed with `"0 uploaded. "` or clipped in the status line.
  - `From Disk` imports local PNG and JPEG files via `StudioService:PromptImportFilesAsync({ "png", "jpg", "jpeg" })` and preserves original raw bytes in `TextureGalleryStorage` (Zstd compressed).
  - Explorer drag-and-drop (`TextureDragData`) accepts `ParticleEmitter`, `Decal`, `Texture`, `Beam`, `Trail`, `ImageLabel`/`ImageButton`, `MeshPart`, `SpecialMesh`, `SurfaceAppearance`, and recursively scans `BasePart` / `Attachment` / `Model` / `Folder` (bounded to ≤ 128 descendants) returning the texture ID when unique and unambiguous. Decal asset IDs pasted by number are intentionally refused because `InsertService:LoadAsset` is prohibited on the Creator Store.

---

## 6. Multi-Emitter Group Editing, Solo Isolation & Preview Safety

Source: `src/plugin/studio/GroupAuthoring.luau`, `GroupEmitterEdit.luau`, `GroupDifferences.luau`, `SpawnBinding.luau`, `SpawnPreview.luau`, `EmitterIsolation.luau`, `src/plugin/ui/GroupPreviewCard.luau`, `GroupEmitterFields.luau`.

- **Selection Card & Group Edit:**
  - Selecting ≥ 2 emitters opens the **Selection** card (`Emit all`, `Stop`, `Loop`, `Solo all`, per-row `Solo` eye, `Roblox` native badge, `×N` multi-stream/burst chips with full-rate tooltips, and right-click inline row editors listing `Stream 1..N` and `Burst 1..N`).
  - Double-clicking a row (or switching tabs) enters **Group Edit** with that emitter as the **starred primary (`★`)**. Every edit in Curves, Emitter (`Stream 1..8`, `Burst 1..8`, `AddStream`, `DeleteStream`, `Life`, `OnFinish`), and Texture applies atomically to all eligible members in **one Studio Undo** while skipping Team-Create locked/blocked members safely.
  - `GroupDifferences` computes exact field-level diffs (`Stream2.value`, `Burst1.every`, `Size`, `FlipbookLayout`, etc.), paints `DiffMark` indicators on affected controls (`GroupEditTargets`), and provides `Go to` navigation and one-click `Match ★` convergence.
- **Live Group Preview with `Either` Hold Timers (`SpawnBinding._queueGroupPreview`):**
  - Group drag previews operate only on active looping members (idle neighbors are never started). Each `GroupOperation` owns both a `Heartbeat:Once` frame hook (`group.frame`) and a cancellable `task.delay` resampler (`group.tick`), both cleaned up on `_finishGroup` and `close`.
  - Each staged copy gets a deterministic per-member seed `seed = (stageOrder * 2654435761) % 4294967296` and samples `Either` via `Schedule.sampleValue`:
    - `config.lifeEither` → sampled per `0.2 s` slot (`math.floor(now / 0.2)`, channel `3`) onto `copy.Lifetime = NumberRange.new(sampledLife)` using actual `pick%` odds (not collapsed into a uniform `NumberRange`).
    - `Stream 1..8` `Either` rates → sampled per `hold = math.max(entry.hold, 0.05)` slot (`math.floor(now / hold)`, base `0` for Stream 1 and `i * 10` for `moreStreams[i]`), summed across unmuted streams only (`Stream 2` continues ticking even if `Stream 1` is muted).
    - `Burst` `Either` counts → sampled per `0.15 s` pulse (`math.floor(now / 0.15)`, `100 * index`, clamped `0..12`, emitting only when `clamped > 0`, so `0`-branch draws stay silent).
  - When any active track uses `Either` (`hasEither == true`), `group.tick` reschedules `_queueGroupPreview` every `max(0.05, minInterval)` seconds so rates and lifetimes keep cycling even while the pointer is held stationary mid-drag.
- **Looping Groups (`studio/spawnpreview/Looping.luau`):**
  - One controller owns a group run. A member that finished waits for the shared next cycle (`_joinsNextCycle`), which reads its settings again, so an edit of one emitter does not restart the others.
  - Solo suspends muted members (`_suspend`, `session:suspend`) instead of ending the group. After Solo a finite Loop brings them back with the next cycle. An endless run has no next cycle, so they return beside it (`_returnsBeside`).
  - Known limit: a single endless emitter with random Lifetime, played without Loop and muted by the Solo of another emitter, has to be played again after Solo ends.
- **Solo Rules (`studio/isolation/Choosing.luau`):**
  - State: `global` (one mask for the place), `groups[effectRoot]` (one mask per effect) and `excluded` (emitters released by hand). `desired(emitter)` returns `nil` when Solo does not control the emitter.
  - `isSoloed` reads the global mask or the mask of the emitter's own effect, so the eyes and the button match a local Solo.
  - Before Solo starts, `hasOthers(areas, mask)` checks that something would be muted. If not, `stopPointlessSolo` turns off only the Solo that covers the same area, or reports that there is nothing to mute. A local Solo of another effect is left alone.
- **Solo Isolation & Preview Lease Safety:**
  - `EmitterIsolation` mutes non-soloed Workspace emitters via `SourceEnabled` leases (`PFX_Muted` attribute + optional `" [muted · PFX]"` Explorer suffix). Right-clicking `Solo all` clears Solo across all emitters (including external/prior-session Solo) in one Undo.
  - `Ctrl+D` duplicates created while an emitter is previewing or soloed are detected via instance-bound ownership (`EmitterIsolation.recoverAdded`), cleaned inside the **same Duplicate history recording** (`appendTo` → 1 `Ctrl+Z` instead of 2), and destroyed soloed clones are pruned from the global Solo mask (`pruneMask`) so they never mute Workspace as ghosts.
  - Editing schedules while idle never auto-fires particles; editing while `Loop` is active hot-swaps via `PreviewSnapshot:reconfigure` without resetting the stopwatch.

---

## 7. Global Settings Search (`SettingsSearch.luau`)

Source: `src/plugin/ui/SettingsSearch.luau`, `src/plugin/ui/SettingsView.luau`, `src/plugin/ui/InputRouter.luau`.

### 7.1 Activation, Header Morph & Tab Indicators
- Triggered by clicking the header **`Search`** loupe button (`IconMasks.Search`, `15 px` at ≤ 115% / `30 px` at > 115% scale in `SettingsScaleControls.luau`; `14 px` inset glyph inside `SearchBox`) or pressing **`Ctrl+F`** while Settings is open.
- Activating search replaces the Settings window title and scale controls with `SearchBox` (`Query` TextBox capped at **80 chars**, live match count, and a `Clear` button that clears text if non-empty or closes search if already empty).
- The Settings tab bar stays visible under a subtle `SearchDim` veil (`BackgroundTransparency = 0.42`, `Interactable = false`), with `5×5 px` Highlight `MatchDot<Tab>` badges lighting up on every tab that has matches.
- A status strip displays `"Searching all sections · edit live"` plus an `Esc` pill; when matches come from context-hidden modules (e.g. searching `emitter` or `flipbook` while Curves is active), a bottom footnote announces `"Includes Emitter & Texture settings"`.

### 7.2 Global 8-Section Catalog, Folding & Ranking
- `catalog(port)` indexes **all 8 settings sections simultaneously** regardless of which editor module is open:
  - Context-scoped sections: `Editor` ("Curve"), `Emitter`, `Texture`
  - Always-visible sections: `Theme`, `Panel`, `Keys`, `Mouse`, `Diagnostics`
- **Matching:** Queries are Unicode NFC-normalized and case-folded via `PresetNames.key()` (`UnicodeNFC` + `UnicodeCaseFold`), split into up to **8 whitespace tokens** (all tokens must match — logical AND). Each entry's haystack combines static section name + title + hint + keywords plus live dynamic data: current keyboard shortcut chord & display string (`Names.display(chord)`), `dynamicHint()`, and `dynamicButton()`. Any shortcut row currently recording a new key stays pinned in results until recording finishes or cancels.
- **Deterministic Ordering:** Section order is `[currentPage, ...contextHiddenPages, ...remainingVisiblePages]`, labeling section headers with `"Current tab"` or `"Hidden in <Module>"` chips. Within each section, rows sort by `rank[page] * 10000 + (titleHit ? 0 : 5000) + entry.order` so title hits always appear above description/keyword hits while preserving natural catalog order.
- **Highlight Backdrop Plates (`renderMarks()`):** Highlights up to 5 matched substrings (supporting both ASCII and multi-byte UTF-8) with rounded accent plates (`Mark1..5`, `BackgroundTransparency = 0.74`, `accent` stroke `0.76`) positioned via `TextService:GetTextSize` (`x0 = floor(endX - pieceW - 1)`, `w = max(4, ceil(pieceW + 2))`) without `RichText` markup, automatically refreshed via `Theme.observe`.

### 7.3 Canonical Inline Editing, Dependency Fixes & 1-Step `Esc`
Every search result invokes the **exact same handlers, validation, `ConfirmDialog` prompts, and Studio Undo history** as its home tab:
- **Inline controls by `entry.kind`:**
  - `"toggle"` / `"flag"` → live `Cards.switch` (`ShowTooltips`, `AutoGameScript`, `NewKeyTangents`, `ShowTimeline`, `FlipbookSync`, etc.).
  - `"choice"` → inline segmented buttons (`EdgeBehavior`, `GrowSpeed` presets `0.02× / 0.1× / 0.3× / 1×`, `FitAccuracy`, `LightBrightness`, `ThemeMode`, `EmitterLayout`, `SelectionPolicy`, `EnvelopeFill`, `GridStyle`, `NewKeyShape`, `BottomNumbers`).
  - `"key"` → `RobotoMono` shortcut recorder button (`port.beginBinding(name)` records live inside search, highlighting `"Press key..."` with `selFill`, auto-revealing the `Keys` tab only if a binding conflict needs resolution) paired with a compact `Remove` (`×`) clear button (`port.removeBinding(name)`).
  - `"action"` → direct execution (`GameScript` dynamic Install / Update / Replace / Open via `runtimePort`, `GameCopy` `"Make copy"`, `Refresh` `"Re-read"`, and `ConfirmDialog`-protected `ResetAllSettings`, `ResetAllShortcuts`, `ResetMouse`).
  - `"open"` / `"mouse"` → `port.reveal(page, targetId, before)` deactivates search, switches to the owning tab, expands collapsed sub-sections (e.g., `Mouse` built-ins), optionally enters live mouse gesture recording (`mouseView.beginRecording`), and scrolls directly to the control on the next Heartbeat.
  - Inline `Example` button opens the matching `SettingsExamples` visual card when available.
- **Blocked-dependency inline repairs (`entry.blocked()`):** When a setting requires another mode/toggle (e.g., `GrowSpeed` while `edgeBehavior ~= "Grow"`, `LifeStripTexture` while `lifeStrip == false`, `LightBrightness` while `themeMode ~= "Light"`), the row shows the amber `statusText` explanation plus a 1-click inline `Fix` button (`"Use Grow"`, `"Turn on"`, `"Use Light"`).
- **Keyboard & Focus Routing (`InputRouter.luau`):** `popups.settingsSearchKey(key, control)` executes **before** `not popups.settingsTyping()` so `Ctrl+F` activates (or selects all text if already open) and **`Esc`** closes only search — never the entire Settings window (`escapeStamp` `0.3 s` guard deduplicates Studio firing `TextBox.FocusLost` with `Escape` before the router sees the key). Deactivating search restores the previous tab and its exact `CanvasPosition`; clicking any tab bar button leaves search and jumps straight to that tab.

---

## 8. Unified Hover Tooltip Engine (`Tooltip.luau`)

Source: `src/plugin/ui/Tooltip.luau`, `src/plugin/ui/TooltipContentView.luau`, `src/plugin/ui/DesignTokens.luau`, `src/plugin/ui/HelpContent.luau`.

- **Auto-Binding & Copy Standard:** `Tooltip.attach(target, fallback, owner?, paintHover?)` tags `Hint` + `PFXAutoHint = true` and attaches immediately to the nearest ancestor `Tooltip` controller (or defers via `AncestryChanged` until parented). Every interactive control carries a short, plain-English `"Name — What it does."` hint with zero self-echoes (`"Size"` → `"Size — Make particles bigger or smaller over their life."`).
- **Exact Hover Delay Matrix (`DesignTokens.timing.tooltipDelay = 0.9 s`):**

| Target State / Attribute | Formula | Effective Delay | Purpose |
| --- | --- | --- | --- |
| Unavailable (`not Active` / `not Interactable` / `Disabled == true`) OR `PFXCompactHint == true` (icon-only narrow controls) | `tooltipDelay` | **`0.9 s`** | Fast explanation when only an icon is visible or a button is disabled |
| Standard controls | `tooltipDelay` | **`0.9 s`** | Default hover delay |
| `PFXShortcutHint == true` (e.g. Shape Bar) | `tooltipDelay + 1` | **`1.9 s`** | Avoids flashing over quick key-shape clicks |
| Explicit numeric `HintDelay` attribute | `2 * clamp(HintDelay, 0, 5)` | **`0..10 s`** (e.g. `2.0 s`) | Custom per-control delay |
| `PFXLongHintDelay == true` (labeled frequent buttons: wide property tabs, left rail modules, Settings gear) | `tooltipDelay * 3` | **`2.7 s`** | Prevents nagging on labeled daily buttons; drops to **`0.9 s`** automatically when `App` switches tabs to icon-only (`PFXCompactHint = true`) |
| `PFXGestureZone == "NumberField"` or `"NumberCaption"` | `tooltipDelay * 3` | **`2.7 s`** | Numeric inputs |
| `PFXGestureZone == "Stop"` or `"StopCapsule"` | `tooltipDelay * 4` | **`3.6 s`** | Color gradient stops |
| Curve / Color inspector fields (`NumberField` + `PFXCurveFieldHintMultiplier = 3` in `EditorView.luau` & `ColorView.luau`) | `0.9 * 3 * 3` | **`8.1 s`** | Unobtrusive guidance on high-frequency `Time`/`Value`/`Envelope` boxes |

- **Auto-Hide, Dismissal & Suppression State Machine:**
  - Non-scrollable tooltips automatically hide after **`DesignTokens.timing.tooltipAutoHide = 7 s`** and pin `dismissedTarget = target` so the hint will not reappear until the pointer leaves and re-enters (`MouseLeave` clears `dismissedTarget`). Scrollable multi-row gesture tooltips remain open while `bodyHovered == true` (with a `0.12 s` leave bridge).
  - Pressing any mouse button or touch (`InputBegan` matching `Touch` or `^MouseButton%d$`), scrolling any ancestor `ScrollingFrame` (`CanvasPosition` change), or hiding any ancestor `GuiObject`/`LayerCollector` immediately dismisses the tooltip without clearing hover outlines or interrupting wheel badges (`wheelBadgeHide = 0.8 s`).
  - `Tooltip.suppress(token, active)` globally blocks all registered hosts while modals or the MMB `ValueLadder` are open, restarting normal delay timing when the last blocker releases.
- **Dynamic Mouse Help & Settings Example Captions (`ui/HelpContent.luau`, `editor/mousegestures/Catalogue.luau`):**
  - `HelpContent.luau` parses the active `MouseGestures` binding (`heldButton(value, word)` and `pressCombo(value)`) so help prose and Settings example popup captions track active defaults and user rebinds live (`1.2.1`): `pan` substitutes `"middle mouse button"` / `"middle button"` from `Gestures.value("pan", mouse)` (`"right mouse button"` / `"right button"` at default, updating dynamically on rebind), and `sortPresets` / `moveCategory` substitute `"Middle-press"` in Frame 1 captions with `pressCombo(...)` (`"Ctrl + Left-press"` at default, updating dynamically on rebind, matching the existing multi-button `ExampleFrames/Mouse_*.luau` artwork). `Catalogue.luau`'s `moveCategory` fallback row matches `"Ctrl + Left"`.

---

## 9. Module Empty States, Themes, Small Layout & Storage

Source: `src/plugin/ui/EmptyField.luau`, `SmallModules.luau`, `ThemeRegistry.luau`, `ThemeTint.luau`, `LightPalette.luau`, `CreateEffectMenu.luau`, `RingMenuView.luau`, `RailResize.luau`, `ExampleRaster.luau`, `src/plugin/editor/Preferences.luau`.

- **Module-Specific Theme-Reactive Empty States (`EmptyField.luau`):**
  - `EmptyField.new(parent, { variant })` supports three variants, all centered around a Highlight icon tile (`selection` / `selStroke` / `accent` 24 px glyph) and `"Select an emitter"` pill (`panel` / `border`), collapsing the tile automatically when container height `< 84 px` (`fitHeight`):
    - **`"Curves"`:** `canvas` backdrop with 9×9 `grid` lines (`BackgroundTransparency = 0.55`) and `Curves` icon.
    - **`"Texture"`:** Transparent overlay (`BackgroundTransparency = 1`, `border` stroke) layered directly over `TextureView`'s live checkerboard backdrop (`checker.Visible = empty.Visible or not preferBlack`) with `Texture` icon and no duplicate bottom status text.
    - **`"Emitter"`:** Rounded `canvas` frame with 3 stylized track lanes (`TrackLane1..3`, `streamBlockBg` / `streamBlockStroke`) and `Emitter` icon inside `SpawnView`'s scroll viewport (`emptyHeight = max(96, logicalSize(scroll).Y - topY - 12 - overlay)`), resetting `CanvasPosition` to zero on empty entry and suppressing duplicate header/status `"Select an emitter"` labels.
  - **Resizing (`SteadyCenter.luau`):** the message keeps its place while the page size changes and glides to the middle (`0.16 s`) after `0.12 s` without a change. A single step above `100 px` counts as docking and moves it at once. It moves by whole steps of `2 px`, and the remainder goes into the `UDim` scale part, so its icon, frame and text are rounded to the screen together.
  - All three variants register live theme/accent tokens and repaint immediately on `Dark` (with custom tint), `Studio`, and `Light` theme or Highlight changes without reopening the panel.
- **Small-Window Top Bar, Separator Tinting & `SmallModules` Active Pills (`mount/Window.luau`, `mount/Layout.luau`, `mount/SmallPanel.luau`, `ui/themeregistry/Helpers.luau`, `ui/SmallModules.luau`):**
  - `panelRoot.ZIndex = 0` (keeping `ClassicWarmImage` at `ZIndex = -1`) and `Gui.paint(panelRoot, "BackgroundColor3", Gui.tint("panel", ...))` + `PanelSizeNotice.new` run **after** `ThemeRegistry.new(...)` mounts, so both the 200% rounding seam and `SmallTopBar` inherit Dark custom tints, Light, and Studio palettes cleanly.
  - `themeregistry/Helpers.luau` defines `isSeparatorRule(property, token)` (`property == "Color"` or `token == "divider" | "menuDivider" | "footerLine"`), passing `emptyGuards` when `ref.guards == nil` so 1 px dividers tint smoothly with the panel instead of falling back to neutral slate, while keeping WCAG `4.5` / `3.0` ink guards enforced on all text-bearing surfaces.
  - `SmallModules.layout(active, module, order, solo, pathsOn)` paints active toggle rows (`Paths` ON and `Solo` ON) in `SmallModulesMenu` with opaque `Gui.tint("selection", DesignTokens.colors.selFill)` pill background (`BackgroundTransparency = 0`) and bright Highlight `Gui.colors.accent` icon color (while the active primary view uses `Theme.highlight` at `0.8` transparency + `selectedStroke`).
- **New Menu (`Ring` & `List`):** Both modes support unified **hold-drag-release** on whichever mouse button opens them (`NewLeftMenu` / `NewRightMenu`: `List`, `Ring`, or `Off`). Stationary click on `List` keeps it open; stationary click on `Ring` cancels. `Ring` displays 4 inner structure quarters (`Full effect`, `Part + emitter`, `Attachment + emitter`, `Emitter only`) and an 8-slot paged outer preset fan (`scroll` to page), pre-warmed via `ExampleRaster` (`< 12 ms` Lua open budget). If `New` sits in the top bank of the left rail, `List` opens below `New` instead of covering it.
- **Customizable Left Rail & Scaling:** All 7 rail tools (`Curves`, `Emitter`, `Texture`, `Solo`, `Select`, `Paths`, `New`) can be dragged (`Ctrl+LMB`) freely between the top and bottom banks (`0..7` split, `railTopCount`, atomic Undo). `PanelScale` scales the entire editor cleanly from **70% to 200%** (`PanelScale.luau` owns all logical↔native coordinate transforms).
- **Resizing the Panel (`graphview/Building.luau`, `graphview/Rendering.luau`, `mount/Lifecycle.luau`):** one step of a window edge changes `AbsoluteSize` of the graph root and of the plot. Both signals call `resized()`, which returns while the graph is drawing, while its page is hidden and when the size equals the last drawn one. A hidden graph is drawn when its page opens. The particle life strip (`ParticleLifeStrip.luau`) redraws directly on the size report of the plot, or on its own report on Color, where there is no plot, so it is drawn in the same frame as the edge in both signal modes. `Icons.refresh` runs only when the panel scale changes. `WidgetCursor` gives the cursor back to Studio for `0.2 s` when two size changes come within `0.2 s`, so it does not fight the resize arrow.
- **Mouse Cursor (`CursorLease.luau`, `WidgetCursor.luau`):** One lease shares `PluginMouse.Icon` between hover and gestures and restores the earlier icon on leave. Every pointer move over the panel claims the resting cursor again: it writes nothing while the icon is still its own and takes the cursor back after Studio replaced it. An active gesture always wins, and a late event outside the panel never claims.
- **Creating with `New` (`EffectPresets.create`):** The built-in effect takes nothing from the preset library, so when it is already the saved choice the library is not read. On an installation that never saved a preset each full read waits for Studio, and presses made meanwhile were lost.
- **Themes & Contrast:** Three themes (`Dark`, `Studio` / native Studio colors, `Light` with `Grey`/`Soft`/`White` brightness levels), customizable Highlight accent (`Mint`, `Blue`, `Violet`, `Pink`, `Lime`, `Silver`, `Studio`, `Custom`), and Dark/Light surface tinting (`ThemeTint` guarantees WCAG ink contrast ratios).
- **Settings Storage (`Plugin:SetSetting`):**
  - Keys: `PrometheusFXPreferencesV2` (prefs `behaviorVersion = 20`, Mouse Gestures `v7`), `PrometheusFXColorPresetsV1`, `PrometheusFXEffectPresetsV1` (Zstd + Base64 transport envelope with optimistic concurrency check and physical-equality cache), plus Texture Recent/Gallery/Grid stores.
  - Fully compatible with both legacy Studio `InstalledPlugins/0/settings.json` and Roblox Studio `0.751+` binary `rbx-storage/p36/` storage.
