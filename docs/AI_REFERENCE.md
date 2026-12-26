# Prometheus FX (PFX) — Technical Architecture & Code-Level Reference for AI / LLM Analysis

> **Purpose of this document:** This is a compact, authoritative, code-verified technical handbook designed for both **AI / LLM assistants** analyzing Prometheus FX and **human engineers** who want to understand every subsystem under the hood without reading all ~171,000 lines of Luau. Every attribute name, tag, formula, state machine, constant, and file path below matches **BuildId `06a410d1ef40`** (`Prometheus FX 1.1`, bundled Runtime **`v32`**, Public API **`v4`**).

---

## 1. System Architecture & Source Map

Prometheus FX is built with Rojo (`plugin.project.json`) into a single self-contained `Model` (`PrometheusFX`) containing three cleanly separated layers:

```text
src/
├── shared/                     # Pure Luau math, types, compilers & identity (zero Roblox Engine/UI service calls)
│   ├── ProductIdentity.luau    # Canonical names, attributes, tags, storage keys, runtime version (32)
│   ├── PropertyDefinitions.luau# Size, Transparency, Squash, Color, Brightness policies & tolerances
│   ├── Types.luau              # Curve document, Key, Channel, Interpolation, Tangent types
│   ├── ValueRange.luau         # Analytic range/bounds enforcement & contact intervals
│   ├── curves/                 # Weighted cubic Bezier math (ScalarCurve, CurvePolynomials, TangentWeights, ColorGradient)
│   └── compile/                # BackendCompiler -> NativeNumberSequence / NativeColorSequence (<= 20 keys), BoundedProof
├── runtime/                    # Zero-dependency client playback runtime ("PFX" v32 / API v4), bundled & installable into games
│   ├── init.luau               # Public API v4: PFX.start / play / spawn / stop / shutdown + AutoPlay watcher
│   ├── AutoPlay.client.luau    # LocalScript bootstrap installed into StarterPlayerScripts ("PFXAutoPlay")
│   ├── Schema.luau             # Authoritative v2 schedule schema + legacy v1 compatibility + tag/attribute ownership
│   ├── ScheduleText.luau       # Canonical compact human-readable parser & encoder for PFXSchedule
│   ├── Schedule.luau           # Stateless deterministic PRNG, Fixed/Between/Either sampling, Hold slots, multi-stream & burst engine
│   ├── Player.luau             # Single-Heartbeat runtime orchestrator, RateLease, LifetimeLease dual-cohort Either arbitration
│   ├── RateLease.luau          # Safe native ParticleEmitter.Rate / Enabled borrowing & authored restoration
│   ├── LifetimeLease.luau      # Safe native ParticleEmitter.Lifetime borrowing for Lifetime Either cohorts
│   ├── Spawn.luau              # Owned carrier copies for PFX.spawn(template, CFrame | Instance)
│   ├── FrameClock.luau         # Shared RenderStepped/Heartbeat frame counter for Lifetime Either fences
│   ├── EditorState.luau        # Authoring-only key stripping & Studio recovery markers
│   └── EditorRecovery.luau     # Recovers Studio preview/Solo markers when entering Play
└── plugin/                     # Roblox Studio editor plugin
    ├── init.server.luau        # Plugin toolbar & DockWidgetPluginGui entry
    ├── App.luau                # Root controller wiring Curves, Emitter, Texture, Group Edit, Solo, New, Paths, Settings
    ├── editor/                 # Pure editor models (EditorSession, Preferences v20, FitAccuracy, MouseGestures v7, ShortcutNames, ThemeTint, ValueLadder, NumericEvaluator, RailLayout, CommandRegistry)
    ├── studio/                 # Roblox Studio integration (DocumentStore, SpawnBinding, SpawnModel, SpawnPreview, SpawnRecovery, GroupAuthoring, GroupEmitterEdit, GroupDifferences, EmitterIsolation, RuntimeInstaller, TextureDragData, TextureImport, EffectPresetStorage)
    └── ui/                     # Native Roblox UI views (GraphView, ColorView, SpawnView, EmitterTrackRow, TimelineStrip, TextureView, TextureChannels, GroupPreviewCard, GroupEmitterFields, CreateEffectMenu, RingMenuView, PathsPopover, SettingsView, SettingsSearch, SmallModules, Tooltip, EmptyField, ExampleRaster, IconMasks)
```

**Hard architectural invariants:**
1. `src/shared/` never imports Roblox Engine or Studio services (`game:GetService`, `Instance.new`, GUI types).
2. `src/runtime/` never imports plugin/editor/UI code and never calls `HttpService` network methods (`RequestAsync`/`GetAsync`/`PostAsync`) or `StudioService`.
3. Every visual icon and settings help illustration is embedded locally via `IconMasks.luau` and `RasterPayloads/` (Zstd + Base64 RGBA masks rendered to `EditableImage`) — zero external image/CDN fetches at runtime.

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
   - The opposing cohort is queued in `run.lifePending` (`due = frame + 1`, cap 256 events) and emitted on the **very next Heartbeat** (`F + 1`) after flipping `Lifetime = NumberRange.new(b)` — guaranteeing Roblox never smears two different lifetimes within one frame fence.
2. **For Streams (Feedback-Corrected Mixture):** On each free Heartbeat frame, `Player` chooses `a` vs `b` with feedback-corrected probability:
   `p = clamp(target + (target * mix.weight - mix.a) / quantum, 0, 1)`
   where `mix.weight` and `mix.a` track actual emitted particle weights (scaled by `TimeScale`), so long-run particle ratios converge tightly to `pick%` even when Burst fences temporarily force a frame to one side. If burst fences force > `±15%` sustained drift beyond the service threshold, `Player` logs a diagnostic warning and cleanly stops the run instead of silently lying.
3. **Safe Restoration:** `LifetimeLease` keeps `Rate = 0` until all owned cohorts clear or expire before restoring the original authored `emitter.Lifetime`.

### 2.7 Global Budget, `TimeScale`, and Public Runtime API v4
- **Global Heartbeat & Budget:** `Player` connects one `RunService.Heartbeat` only while runs/works are active (`0` idle connections). Each step rotates a fair cursor (`processingOffset`) across active runs with `processingBudget = 1024` transitions/frame (`<= 64` per individual schedule call).
- **`TimeScale`:** `dt` is scaled by `emitter.TimeScale`; at `TimeScale == 0`, timers, stream slots, and `Vanish` deadlines freeze cleanly.
- **Public API v4 (`ReplicatedStorage.PFX`, `src/runtime/init.luau`):**
  - `PFX.start()` — starts `AutoPlay` watching `CollectionService` tags `PFXAutoPlay` (and legacy `RTFXAutoPlay`), `PFXTimedStream`, `PFXBurst`, plus `AncestryChanged`, `Enabled`, and schedule attribute changes. Invoked automatically by `StarterPlayerScripts.PFXAutoPlay`.
  - `PFX.play(target: Instance, options?: { seed: number? }): Handle` — plays a `ParticleEmitter` or all descendant emitters in a container. Returns a group `Handle` (`stop("Complete" | "Kill")`, `isPlaying()`, `finished` signal, `emissionFinished` signal, `instance`).
  - `PFX.spawn(template: Instance, at: CFrame | Instance, options?: { seed: number? }): Handle` — clones `template` into an owned temporary carrier (following moving `Attachment`s or `BasePart`s without reparenting parts into `Attachment`s, wrapping emitters under `Terrain` cleanly), plays it, preserves frozen native tails, and destroys the copy once complete/killed.
  - `PFX.stop(target: Instance | Handle, mode?: "Complete" | "Kill")`
  - `PFX.shutdown()` — disconnects all listeners and restores every active lease cleanly.

### 2.8 Canonical `PFXSchedule` Text Format & Scene Attributes / Tags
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
| `PFXRuntimePackage`, `PFXRuntimeVersion`, `PFXRuntimeSourceHash` | Installer | Runtime bundle ownership, version (`32`), and source integrity digest |

---

## 3. Curves & Envelope Engine (`Size`, `Transparency`, `Squash`)

Source: `src/shared/curves/`, `src/shared/compile/`, `src/plugin/editor/EditorSession.luau`, `src/plugin/editor/FitAccuracy.luau`, `src/plugin/ui/GraphView.luau`.

- **Authoring Model:** Up to **256 authored keys** per curve (`maxDocumentBytes = 65536`), normalized particle-age domain `[0, 1]`. Each key has `id` (GUID), `t`, `value`, `interpolation` (`Linear` | `Cubic` | `Constant`), `tangentMode` (`Auto` | `Broken`), `inSlope`, `outSlope`, and Bezier time weights `inWeight`, `outWeight` (default `1/3`, producing Hermite cubics; clamped to preserve strictly monotone time inversion).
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
  - `edgeBehavior`: **`Grow`** (smoothly extends vertical bounds while dragging past top/bottom, staging `pendingBounds` while `s.constraintWork ~= nil` so `QFWheel` coalescing never jitters), **`Free`** (allows dragging off-canvas), or **`Stop`** (clamps to visible bounds with `Bump` contact highlight). Optional `Refit on release` re-frames after drag end.
  - **Off-canvas Envelope whiskers & Tangent handles:** When an Envelope whisker leaves the visible plot, its handle stays pinned (`-2 px` clamp) at the plot edge and remains draggable without losing selection. When a steep off-screen Tangent handle is pulled back, `GraphView` wraps displaced angular delta into `[-π, π]`, smoothly decays offset via `turn / (1 + delta.Magnitude / 24)`, and guards against crossing vertical (`0.55 px` margin) so handles never snap/flip 180°–360°.
  - **Dual-axis Snap:** Time snaps to `snapStep` (default `0.05`); Value simultaneously snaps to a dynamic `1-2-5` step (`Graph.valueStep`) scaled to the visible Y span (e.g., `0.05` on `0..1`, `0.5` on `0..10`).
  - **Precision Entry & Value Ladder:** Numeric fields support bounded arithmetic (`+`, `-`, `*`, `/`, `^`, unary `-`, relative expressions like `*2` or `+0.25`, `x` variable in group edits) without `loadstring`. Holding **MMB** opens the centered Houdini-style `ValueLadder` (`0.001` .. `100` step rows) and suppresses hover tooltips while active.

---

## 4. Color Gradients & HDR Brightness

Source: `src/shared/compile/NativeColorSequence.luau`, `src/plugin/editor/ColorChroma.luau`, `src/plugin/ui/ColorView.luau`, `src/plugin/studio/ColorLighting.luau`.

- **Native Compilation:** Compiles arbitrary multi-stop RGB gradients (including zero-gap hard color steps) to ≤ 20 `ColorSequenceKeypoint`s while accounting for float32 time quantization so hard-step pairs never smear.
- **Per-Stop Hue & Saturation Memory (`ColorChroma`):** Keyed per `(documentId, keyId)`. Dragging a stop's Brightness down to pure black (`V = 0`) or up to pure white (`S = 0`) remembers its original Hue and Saturation so dragging back restores the original color (e.g., pink → black → dark pink, instead of gray). Explicitly picking a neutral color via picker/Hex/preset resets that stop's memory; replacing a preset clears old document memory (`forgetDocument`).
- **Multi-Stop Interaction:** `Shift+LMB` and `Ctrl+LMB` multi-select stops; `Ctrl+RMB` (`deleteSelectedKeys`) bulk-deletes selected stops (preserving at least 1 stop); clicking empty ramp or empty inspector space clears selection (with interactive-control hit guard so `DeleteStop` and inputs remain clickable); `MMB` on gradient presets hides them immediately; proportion resize (`Ctrl+LMB` drag) and Saved Colors deletions record native Studio Undo waypoints scoped to the owning window.
- **HDR Brightness & Lighting:** Toggle between `Color` gradient and `Brightness` curve (`0..10000` HDR) plus live `LightInfluence` and `LightEmission` sliders (`ColorLighting`).

---

## 5. Texture Inspector, RGBA Channels & Flipbooks

Source: `src/plugin/ui/TextureView.luau`, `src/plugin/ui/TextureChannels.luau`, `src/plugin/ui/TextureChannelPixels.luau`, `src/plugin/studio/TextureDragData.luau`, `src/plugin/studio/TextureImport.luau`.

- **RGBA Channel Preview & Universal Alpha Fallback:**
  - When `AssetService:CreateEditableImageAsync` can read the texture (≤ 1024×1024, owned or `From Disk`), `TextureChannelPixels` performs exact per-pixel RGBA8 extraction (`R`, `G`, `B`, `A`, or any combination).
  - When Roblox refuses pixel readback (e.g., built-in `.dds` assets like `sparkles_main.dds` or unowned Creator Store assets), `TextureChannels` automatically activates **Hardware Fallback** without losing playback or zoom:
    - Single/combined RGB channels tint the native `ImageLabel` via `ImageColor3 = ThemeTokens.channelTint[mask]`.
    - Pure **Alpha (`A`)** renders an **inverted alpha silhouette** (`ImageColor3 = #000000` over opaque `ThemeTokens.channelAlphaBacking = #FFFFFF` backing, showing the crisp note `"Inverted alpha: black = opaque, white = clear"`).
- **Flipbooks:** Detects `FlipbookLayout` (`Grid2x2`, `Grid4x4`, `Grid8x8`, `Custom` with `FlipbookSizeX/Y`), animates frames in real time at `FlipbookFramerate`, and syncs frame preview with the Emitter life strip when enabled.
- **From Disk, Recent, Gallery & Explorer Drop:**
  - `From Disk` imports local PNG/JPEG/BMP/TGA via `StudioService:PromptImportFile` and preserves original raw bytes in `TextureGalleryStorage` (Zstd compressed).
  - Explorer drag-and-drop (`TextureDragData`) accepts `ParticleEmitter`, `Decal`, `Texture`, `Beam`, `Trail`, `ImageLabel`/`ImageButton`, `MeshPart`, `SpecialMesh`, `SurfaceAppearance`, and recursively scans `BasePart` / `Attachment` / `Model` / `Folder` (bounded to ≤ 128 descendants) returning the texture ID when unique and unambiguous. Decal asset IDs pasted by number are intentionally refused because `InsertService:LoadAsset` is prohibited on the Creator Store.

---

## 6. Multi-Emitter Group Editing, Solo Isolation & Preview Safety

Source: `src/plugin/studio/GroupAuthoring.luau`, `GroupEmitterEdit.luau`, `GroupDifferences.luau`, `SpawnBinding.luau`, `SpawnPreview.luau`, `EmitterIsolation.luau`, `src/plugin/ui/GroupPreviewCard.luau`, `GroupEmitterFields.luau`.

- **Selection Card & Group Edit:**
  - Selecting ≥ 2 emitters opens the **Selection** card (`Emit all`, `Stop`, `Loop`, `Solo all`, per-row `Solo` eye, `Roblox` native badge, `×N` multi-stream/burst chips with full-rate tooltips, and right-click inline row editors listing `Stream 1..N` and `Burst 1..N`).
  - Double-clicking a row (or switching tabs) enters **Group Edit** with that emitter as the **starred primary (`★`)**. Every edit in Curves, Emitter (`Stream 1..8`, `Burst 1..8`, `AddStream`, `DeleteStream`, `Life`, `OnFinish`), and Texture applies atomically to all eligible members in **one Studio Undo** while skipping Team-Create locked/blocked members safely.
  - `GroupDifferences` computes exact field-level diffs (`Stream2.value`, `Burst1.every`, `Size`, `FlipbookLayout`, etc.), paints `DiffMark` indicators on affected controls (`GroupEditTargets`), and provides `Go to` navigation and one-click `Match ★` convergence.
- **Solo Isolation & Preview Lease Safety:**
  - `EmitterIsolation` mutes non-soloed Workspace emitters via `SourceEnabled` leases (`PFX_Muted` attribute + optional `" [muted · PFX]"` Explorer suffix). Right-clicking `Solo all` clears Solo across all emitters (including external/prior-session Solo) in one Undo.
  - `Ctrl+D` duplicates created while an emitter is previewing or soloed are detected via instance-bound ownership (`EmitterIsolation.recoverAdded`), cleaned inside the **same Duplicate history recording** (`appendTo` → 1 `Ctrl+Z` instead of 2), and destroyed soloed clones are pruned from the global Solo mask (`pruneMask`) so they never mute Workspace as ghosts.
  - Editing schedules while idle never auto-fires particles; editing while `Loop` is active hot-swaps via `PreviewSnapshot:reconfigure` without resetting the stopwatch.

---

## 7. Workspace, Customization, Settings & Storage

Source: `src/plugin/ui/CreateEffectMenu.luau`, `RingMenuView.luau`, `RailResize.luau`, `ThemeRegistry.luau`, `ThemeTint.luau`, `LightPalette.luau`, `ExampleRaster.luau`, `src/plugin/editor/Preferences.luau`.

- **New Menu (`Ring` & `List`):** Both modes support unified **hold-drag-release** on whichever mouse button opens them (`NewLeftMenu` / `NewRightMenu`: `List`, `Ring`, or `Off`). Stationary click on `List` keeps it open; stationary click on `Ring` cancels. `Ring` displays 4 inner structure quarters (`Full effect`, `Part + emitter`, `Attachment + emitter`, `Emitter only`) and an 8-slot paged outer preset fan (`scroll` to page), pre-warmed via `ExampleRaster` (`< 12 ms` Lua open budget). If `New` sits in the top bank of the left rail, `List` opens below `New` instead of covering it.
- **Customizable Left Rail & Scaling:** All 7 rail tools (`Curves`, `Emitter`, `Texture`, `Solo`, `Select`, `Paths`, `New`) can be dragged (`Ctrl+LMB`) freely between the top and bottom banks (`0..7` split, `railTopCount`, atomic Undo). `PanelScale` scales the entire editor cleanly from **70% to 200%** (`PanelScale.luau` owns all logical↔native coordinate transforms).
- **Themes, Contrast & Small-Window Polish:** Three themes (`Dark`, `Studio` / native Studio colors, `Light` with `Soft`/`Paper`/`White` levels), customizable Highlight accent (`Mint`, `Blue`, `Orange`, `Pink`, `Lime`, `Purple`, `Studio`, `Custom`), Dark/Light surface tinting (`ThemeTint` guarantees WCAG ink contrast ratios while tinting 1 px separators cleanly), Global Settings Search (`SettingsSearch.luau`, `Ctrl+F` across all 8 settings groups with inline editing & keybind recording), plain-English tooltips (`Tooltip.luau`, `0.9 s` compact / `2.7 s` labeled frequent / `7 s` auto-hide), theme-reactive module empty states (`EmptyField.luau`), and small-layout `SmallTopBar` tinting + active `Paths`/`Solo` pill indicators in `SmallModules.luau`.
- **Settings Storage (`Plugin:SetSetting`):**
  - Keys: `PrometheusFXPreferencesV2` (prefs `behaviorVersion = 20`, Mouse Gestures `v7`), `PrometheusFXColorPresetsV1`, `PrometheusFXEffectPresetsV1` (Zstd + Base64 transport envelope with optimistic concurrency check and physical-equality cache), plus Texture Recent/Gallery/Grid stores.
  - Fully compatible with both legacy Studio `InstalledPlugins/0/settings.json` and Roblox Studio `0.751+` binary `rbx-storage/p36/` storage.
