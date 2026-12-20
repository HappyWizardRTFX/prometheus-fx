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

## Note on Roblox Creator Store Availability

Roblox's automated Creator Store scanner flagged the initial store submission under an automated false positive (`Misusing Roblox Systems` — likely triggered by embedded Base64/Zstd UI icon masks and local module references in our ~171,000-line codebase). An appeal is in progress; in the meantime, **Prometheus FX 1.0.0** is fully open-source under the MIT license and ready to install in 10 seconds directly from this GitHub Release.
