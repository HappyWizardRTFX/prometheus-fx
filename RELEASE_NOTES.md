# Prometheus FX 1.2.1 — Release Notes

- **BuildId:** `ff8fb24953e5`
- **Bundled Game Runtime:** `PFX` v33 (Public API v4)
- **License:** MIT (Free & Open Source)

## Downloads

| File | Purpose | SHA-256 |
| --- | --- | --- |
| `PrometheusFX.rbxm` / `PrometheusFX-1.2.1.rbxm` | **Main Roblox Studio plugin (1-file drop-in install)** — includes the full editor and bundled `PFX` runtime v33 | `87c9da8124119a7d0e00876121150a60aed40778a123421a103d65f06fca024e` |
| `PFX-Runtime-v33.rbxm` | *(Optional)* Standalone `PFX` runtime module for manual project installation (already bundled inside `PrometheusFX.rbxm`) | `b6b4dedbbc167a694b5f409eca4d6a329a9fd39bfe50ac260cac2408e76d3d83` |
| `SHA256SUMS.txt` | Checksums for release verification | — |

## What's New in 1.2.1

A focused maintenance release building on [Prometheus FX 1.2.0](https://github.com/HappyWizardRTFX/prometheus-fx/releases/tag/v1.2.0) and its [illustrated guide](https://github.com/HappyWizardRTFX/prometheus-fx/blob/main/docs/GUIDE.md).

### Texture multi-upload
- **Saved asset IDs are never lost on a failed apply.** If the last selected image in a multi-image upload was already uploaded to Roblox and applying it to the emitter fails (for example, when the emitter is locked or removed), Prometheus FX keeps the saved asset ID intact instead of clearing it and suggests clicking **Use on emitter** to retry.
- **Clean multi-selection after every transition.** Picking a **Recent** texture, typing a Texture ID, removing a **From Disk** item, restoring it with Undo, or switching back to an emitter with **Try on** now clears stale multi-selection entries and resets the `Shift+click` range anchor so the Upload count and ranges always match what is shown.
- **Clear Creator Store permission message during batch uploads.** When a multi-image upload triggers Roblox's first-time Asset Creation permission prompt, the status line shows the complete instruction directly instead of prefixing it with `"0 uploaded. ..."` and clipping the end.

### Mouse settings & help examples
- **Correct captions for moving curve presets and color categories.** The Settings example popups for **Reorder curve presets** and **Reorder gradient categories** now match the active gesture (`Ctrl + Left-press` by default) and update dynamically if rebound, matching the already-corrected artwork and tooltip text.
- **Dynamic Pan wording and consistent metadata.** Rebinding **Move the view (Pan)** now updates both its description and example caption to the chosen button, and the **Reorder gradient categories** fallback description matches `Ctrl + Left`.

### Documentation
- Clarified the Texture upload permission note in the [illustrated guide](https://github.com/HappyWizardRTFX/prometheus-fx/blob/main/docs/guide/color-and-texture.md) and [controls troubleshooting table](https://github.com/HappyWizardRTFX/prometheus-fx/blob/main/docs/guide/controls.md) for both **Creator Store** installs (**Allow** / **Plugins → Manage Plugins → Asset Creation**) and manual `.rbxm` installs (**Studio Settings → Advanced → Allow Local Plugins To Create Assets**).

---

# Prometheus FX 1.2.0 — Release Notes

- **BuildId:** `45fd085af827`
- **Bundled Game Runtime:** `PFX` v33 (Public API v4)
- **License:** MIT (Free & Open Source)

## Downloads

| File | Purpose | SHA-256 |
| --- | --- | --- |
| `PrometheusFX.rbxm` / `PrometheusFX-1.2.0.rbxm` | **Main Roblox Studio plugin (1-file drop-in install)** — includes the full editor and bundled `PFX` runtime v33 | `4839d2829aa6ebc1b354f66f8740ebf6fd5c2a6a5d42b3e919976518d715e9d2` |
| `PFX-Runtime-v33.rbxm` | *(Optional)* Standalone `PFX` runtime module for manual project installation (already bundled inside `PrometheusFX.rbxm`) | `b6b4dedbbc167a694b5f409eca4d6a329a9fd39bfe50ac260cac2408e76d3d83` |
| `SHA256SUMS.txt` | Checksums for release verification | — |

## What's New in 1.2.0

**New here?** The [illustrated guide](https://github.com/HappyWizardRTFX/prometheus-fx/blob/main/docs/GUIDE.md) shows every main function in small films of the real panel.

### Solo and Loop
- An emitter released from Solo follows the next Solo again.
- The eyes and the Solo button show a Solo of one effect correctly. Clicking an eye no longer mutes everything else.
- When there is nothing left to mute, Solo says so. A Solo that mutes no one turns itself off and leaves the Solo of other effects alone.
- Turning Solo on during a Loop no longer stops the whole group or makes muted emitters lose their Loop.
- Editing one emitter of a looping group no longer restarts all of them. Emitters of different length start every cycle together.

### Vanish and Runtime `v33`
- Moving **Vanish** to a moment that has already passed clears the particles on the next frame. Before, the edit was ignored until the effect played again.
- This also works after the last particle was emitted, with several Streams and Bursts.
- Places that already contain the game script: open **Emitter → In game** and click **Update script**.

### Creating effects
- Quick presses of **New** create an effect each time. Before, every second press could be lost.

### Color
- The first opening of Color takes about 30–40 ms instead of about 150 ms.
- Saved gradients that arrive a moment later never interrupt a drag, a tab name you are typing or an **Undo** message.

### Texture
- **Several images, one Upload.** `Shift+click` selects a row of From Disk images, `Ctrl+click` adds or removes one, and **Upload 4** sends them all. The last selected image goes on the emitter. Images that are already on Roblox are not sent again. If one fails, the others still go and the message names it.
- Files that cannot be opened are named together with the reason: wrong type, empty, too large, or no room left (16 files or 64 MiB).
- The first upload explains which Studio permission is needed instead of reporting a failure.
- Selecting a texture no longer rebuilds the whole gallery.

### Panel
- Resizing the panel does less work: one step drew the graph up to three times, also while another page was open, and went through every icon. The particle life strip no longer follows one frame late.
- "Select an emitter" no longer trembles while you drag the panel border. It waits and then moves to the middle.
- The hints for moving curve presets and color categories name the right action: hold `Ctrl` and drag with the left button. The hint for deleting a key says that a right-click deletes one key and `Ctrl` + right-click all selected ones.
- The size of the numbers below the graph applies to the open panel at once.
- The mouse cursor belongs to the panel over its whole area and returns after Studio replaced it.
- Turning off the automatic game script right after the panel opens is respected.
- Clearer messages in the group card, and a very small graph no longer causes an error.

### For developers
- `App.luau` went from 7,045 lines to about 160. Its parts live in `src/plugin/mount/`, and large views and controllers have a folder of their own modules with typed contexts.

---

# Prometheus FX 1.1.0 — Release Notes

- **BuildId:** `06a410d1ef40`
- **Bundled Game Runtime:** `PFX` v32 (Public API v4)
- **License:** MIT (Free & Open Source)

## Downloads

| File | Purpose | SHA-256 |
| --- | --- | --- |
| `PrometheusFX.rbxm` / `PrometheusFX-1.1.0.rbxm` | **Main Roblox Studio plugin (1-file drop-in install)** — includes the full editor and bundled `PFX` runtime v32 | `959bcd02a4c69d4228b12905198f12d3dd17828a5671ad1fb2decda8cacbd5c5` |
| `PFX-Runtime-v32.rbxm` | *(Optional)* Standalone `PFX` runtime module for manual project installation (already bundled inside `PrometheusFX.rbxm`) | `3343ca921622c5f7fef5cad9763e76207a96b9566e058836a81ad2c4f9ecce28` |
| `SHA256SUMS.txt` | Checksums for release verification | — |

## What's New in 1.1.0

### Global Settings Search (`Ctrl+F` & Header Search Icon)
- Search across **every setting in the entire plugin** from one search bar in Settings (no matter which tab is open): Themes, Highlight colors, Panel Scale, Curve & Graph options, Emitter & In-Game script controls, Texture, Mouse gestures, and Keyboard shortcuts.
- Matches highlight in your active Highlight color and support **live inline editing** right inside search results (toggles, dropdown choices, `GrowSpeed` presets with one-click `"Use Grow"`, live keybind recording/clearing, `Esc` to close search cleanly, and confirmed resets).

### Plain-English Tooltips & Module Empty States
- Every interactive control across wide and narrow/icon-only layouts now shows a short, plain-English tooltip explaining what the button does (no missing labels or 1-word self-echoes).
- Smart tooltip timing: quick `0.9 s` hover on icon-only/disabled buttons so compact UI stays clear, relaxed `2.7 s` delay on labeled everyday buttons so hints don't get in your way, `7 s` auto-hide, and instant hide on click/drag.
- Module-specific **`Select an emitter`** empty states for **Curves** (grid canvas), **Texture** (checkerboard field preserving dark background choice), and **Emitter** (track lanes), reacting live to Dark Custom Tint, Light, and Studio themes plus Highlight color changes.

### Deep `Either` Reliability Overhaul & Bundled `PFX` Runtime `v32`
- **Live fractional emission carry (`Schedule.reconfigureV2`):** Editing any track or continuously dragging low `Either` stream rates (`Stream 1..8`, `Once`, `Repeat`, `Forever`) preserves accumulated fractional emission instead of dropping particles.
- **Zero `t = 0` Burst double-fire:** Changing a Burst count or neighboring track between the two `Lifetime Either` phases no longer replays an already-started Burst.
- **Exact `Lifetime Either` side preservation:** Editing, swapping, or zeroing `A` / `B` between Burst phases keeps queued particles on their assigned side (`A` or `B`) while preserving frame fences and service limits.
- **Live Group Preview `Either`:** Holding a drag still in Group Edit keeps `Either` streams flickering on their `hold` interval, samples `Particle life: Either` using `Chance`, respects `Mute` / `Solo` / `Stream 2..8`, and never starts idle neighbors.
- **Mode-switching lifecycle fix:** Switching `Stream (Either) → Both → Burst (Either) → Stream (Either)` without Loop now immediately returns to active emission instead of getting stuck in draining state.
- **Instant in-game Play readiness:** `AutoGameScript` installs the bundled `PFX` `v32` runtime on the same frame after enabling `Either` (~26–35 ms), so pressing **Play** immediately emits particles on the client in both Immediate and Deferred signal delivery modes.

### Small-Window Theme & `Paths` Indicator Fixes
- Fixed the top bar and 1 px divider staying neutral grey in compressed small-window layouts across Dark Custom Tint, Light, and Studio themes.
- Enabled **`Paths`** (and **`Solo`**) rows inside the compact module dropdown now show an active Highlight pill and bright icon so their on/off state is immediately clear.

---

# Prometheus FX 1.0.0 — Release Notes

- **BuildId:** `491ee1cf3ed2`
- **Bundled Game Runtime:** `PFX` v30 (Public API v4)
- **License:** MIT (Free & Open Source)

## Downloads

| File | Purpose | SHA-256 |
| --- | --- | --- |
| `PrometheusFX.rbxm` | **Main Roblox Studio plugin (1-file drop-in install)** — includes the full editor and bundled `PFX` runtime v30 | `1e7f1f138f427ba7cbb6b3deeb0e01de4bcffe92d00447cd1740469f07f2749f` |
| `PFX-Runtime-v30.rbxm` | *(Optional)* Standalone `PFX` runtime module for manual project installation (already bundled inside `PrometheusFX.rbxm`) | `17773262106f50d8652a8f4f8345a570c239cef276bdaf2f2c04c1ab2c8a2632` |
| `SHA256SUMS.txt` | Checksums for release verification | — |

## Highlights in 1.0.0

### Curves & Envelope (`Size`, `Transparency`, `Squash`)
- Weighted cubic Bezier authoring with up to **256 authored keys** compiled to exact 20-key native Roblox `NumberSequence`s with analytic extrema and float32 quantization guarantees.
- `Smooth`, `Broken`, `Linear`, and `Step` key modes; unclipped off-canvas tangent drag with smooth pull-back; off-canvas edge-pinned Envelope whiskers; dynamic `1-2-5` Time + Value snapping; middle-mouse Houdini-style Value Ladder; and inline math expression evaluation (`+`, `-`, `*`, `/`, `^`).
- Configurable `Fit accuracy` (`Loose`, `Normal`, `Precise`, `Custom`) showing live point counts, built-in curve templates (right-click to mirror/reverse), and custom curve library.

### Color Gradients & HDR Brightness
- Multi-stop RGB gradient editor with hard-step quantization guards, Shift/Ctrl multi-stop selection, empty-space deselection, and per-stop **Hue & Saturation memory** when dragging Brightness through pure black (`0`) or pure white.
- Separate HDR `Brightness` curve plus `LightInfluence` and `LightEmission` controls, categorized gradient presets, and Saved Colors with native Studio `Ctrl+Z` Undo.

### Multi-Stream (`1..8`), Multi-Burst (`1..8`) & Randomization (`Fixed` / `Between` / `Either`)
- Layer up to **8 independent continuous Streams** and up to **8 independent Bursts** on one emitter with live timeline lanes, per-track Mute/Delete, and `Forever` / `Once` / `Repeat` modes.
- Every Spawn Rate, Burst Count, and Particle Lifetime supports **`Fixed`**, **`Between`** (continuous/integer range), and **`Either`** (two discrete values with custom `%` odds).
- Live in-place preview updates without resetting the elapsed timer; single-`Ctrl+Z` preview recovery on `Ctrl+D` duplicates; `Fade out` (`Complete`) and `Vanish` (`Kill`) endings; one-click in-game `PFX` runtime installer (`v30`) and copy-ready Luau `PFX.play` / `PFX.spawn` snippets.

### Texture Inspector, RGBA Channels & Flipbooks
- Live Texture zoom/pan, Flipbook grid playback, `From Disk` local texture import, Recent & Gallery caches, and Explorer drag-and-drop (including nested `Folder` / `Model` / `BasePart` / `Decal` / `Texture` / `MeshPart`).
- Live **R / G / B / A** channel inspection with **Universal Alpha Preview Fallback** (hardware-tinted inverted alpha silhouette when Roblox's `CreateEditableImageAsync` refuses built-in `.dds` or unowned assets).

### Multi-Emitter Group Editing, Solo & Customizable Workspace
- Multi-select emitters in Explorer to view the **Selection** card (`Emit all`, `Solo all` with RMB instant clear, per-row `×N` stream/burst chips, and right-click inline editors).
- Full Group Edit parity across Curves, Emitter (`Stream 1..8` & `Burst 1..8`), and Texture with `DiffMark` highlights, difference popover, `Go to`, and one-click `Match ★`.
- Fast **New** menu supporting both **Radial Ring** (4 inner structures + paged outer preset fan) and **List** with unified hold-drag-release, **Quick Favorites (`Q`)**, 3D **Paths** preview, customizable **Left Rail** (`0..7` top/bottom split), rebindable Mouse & Keyboard gestures, **Dark / Studio / Light** themes with custom tint, and **70%–200%** Panel Scale.

## Roblox Creator Store

**Prometheus FX 1.0.0** is now live and free on the official [**Roblox Creator Store**](https://create.roblox.com/store/asset/104544525345678) for 1-click installation in Roblox Studio — or install manually in 10 seconds with the single `PrometheusFX.rbxm` file attached below.
