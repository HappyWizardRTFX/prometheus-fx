<p align="center">
  <img src="docs/screenshots/icon.png" alt="Prometheus FX" width="96" height="96">
</p>

<h1 align="center">Prometheus FX</h1>

<p align="center">
  <b>A free, open-source particle &amp; VFX editor plugin for Roblox Studio.</b><br>
  Shape curves, layer streams and bursts, inspect RGBA textures &amp; flipbooks, and edit multi-emitter groups in one docked panel — with your scene in view.
</p>

<p align="center">
  <a href="https://create.roblox.com/store/asset/104544525345678"><img alt="Get on Roblox Creator Store" src="https://img.shields.io/badge/Roblox%20Creator%20Store-Free%20Install-00a2ff?style=for-the-badge&logo=roblox"></a>
  <a href="https://github.com/HappyWizardRTFX/prometheus-fx/releases/latest"><img alt="Download PrometheusFX.rbxm" src="https://img.shields.io/badge/Download-PrometheusFX.rbxm-2ea44f?style=for-the-badge"></a>
  <a href="https://github.com/HappyWizardRTFX/prometheus-fx/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/HappyWizardRTFX/prometheus-fx?style=for-the-badge&color=f5a623"></a>
  <a href="docs/GUIDE.md"><img alt="Illustrated guide" src="https://img.shields.io/badge/Guide-with%20films-ff5a7a?style=for-the-badge"></a>
  <a href="docs/AI_REFERENCE.md"><img alt="AI / LLM Docs" src="https://img.shields.io/badge/Docs-AI%20%2F%20LLM%20Reference-38b2ac?style=for-the-badge"></a>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/License-MIT-blue?style=for-the-badge"></a>
</p>

<p align="center">
  <img src="docs/screenshots/01-curves.png" alt="Prometheus FX Curve Editor showing Size curve, Envelope bounds, template strip and tangent modes" width="100%">
</p>

---

## Learn It: the Illustrated Guide

**[Open the guide](docs/GUIDE.md)**: short pages in simple words, with a small film of the real panel for every main function.

| | |
| --- | --- |
| [Make your first effect](docs/GUIDE.md) | [Curves](docs/guide/curves.md) |
| [Exact values and math](docs/guide/exact-values.md) | [Color and your own pictures](docs/guide/color-and-texture.md) |
| [Bursts, timing, groups and your game](docs/guide/emitter.md) | [Every key and mouse action](docs/guide/controls.md) |

---

## What's New in v1.2.0

- **Upload several images at once:** open images from your computer, select a row with `Shift+click` (or one by one with `Ctrl+click`) and press **Upload** once. The last selected image goes on the emitter.
- **Less work while you resize the panel:** the graph is drawn at most once or twice for each step instead of up to three times, and not at all while another page is open.
- **Steady empty page:** "Select an emitter" stays still while you drag the panel border and moves to the middle when you stop.
- **Solo you can trust:** the eyes and the Solo button always show what really plays, Solo works again right after you release an emitter, and a Loop keeps every emitter when you turn Solo on and off.
- **Group Loop stays together:** editing one emitter no longer restarts the others, and emitters of different length no longer drift apart.
- **Vanish edits apply at once:** move **Vanish** to an earlier moment while the effect plays and the particles clear, in the preview and in the game (bundled Runtime `v33`).
- **Quick New:** pressing **New** several times in a row creates an effect every time.
- **Color opens about four times faster** the first time you use it.
- **Clearer texture import:** skipped files are named with the reason, and the first upload explains the Studio permission it needs.
- **Easier to read source:** the 7,000-line `App.luau` is now about 160 lines plus small modules with one job each.

Full changelog & SHA-256 checksums: [**Release v1.2.0**](https://github.com/HappyWizardRTFX/prometheus-fx/releases/tag/v1.2.0) · [**RELEASE_NOTES.md**](RELEASE_NOTES.md)

---

## Why Prometheus FX

Make a spark flare, hang in the air, then fade. In Roblox Studio, tuning a `ParticleEmitter` usually means juggling tiny popup sequence windows, manual scripts for bursts, and blind texture IDs. **Prometheus FX** brings ideas from more than seven AAA game engines into one fast, customizable Roblox Studio panel:

- **Precision Curves & Envelope (`Size`, `Transparency`, `Squash`).** Author up to 256 weighted cubic Bezier keys with `Smooth`, `Broken`, `Linear`, and `Step` modes, unclipped off-canvas tangent handles, edge-pinned Envelope whiskers, live `1-2-5` Time + Value snap, a middle-mouse Houdini-style Value Ladder, inline math expressions (`*2`, `+0.5`, `^2`), and exact 20-key native `NumberSequence` compilation with live point-count readouts (`Loose`, `Normal`, `Precise`, `Custom`).
- **Color Gradients & HDR Brightness.** Multi-stop RGB gradients with hard-step guards, Shift/Ctrl multi-stop editing, per-stop **Hue & Saturation memory** when adjusting Brightness through black or white, separate HDR `Brightness` curves, `LightInfluence` / `LightEmission` sliders, categorized presets, and Saved Colors with native `Ctrl+Z`.
- **Multi-Stream (`1..8`), Multi-Burst (`1..8`) & Randomization.** Layer up to 8 independent Streams and 8 Bursts on a live timeline. Run `Forever`, `Once`, or `Repeat`. Pick **`Fixed`**, **`Between`** (range), or **`Either`** (two exact values with custom `%` odds) for Spawn Rate, Burst Count, and Particle Lifetime — plus `Hold` ("New pick every X s") for dynamic stream pacing.
- **Texture Inspector, RGBA Channels & Flipbooks.** Zoom and pan textures, preview flipbook grids in motion, paste any Roblox texture ID/URL or test local textures from disk, and inspect individual **R / G / B / A** channels (including a universal inverted-alpha fallback for built-in `.dds` and unowned assets).
- **Group Editing & Solo Isolation.** Select multiple emitters to preview together (`Emit all`), **Solo** any layer (right-click `Solo all` to clear everything in one step), edit individual tracks inline with right-click, or edit the entire group at once with `DiffMark` indicators, `Go to`, and one-click `Match ★` across Curves, Streams, Bursts, and Textures.
- **Built for Speed & Customization.** Search every setting from anywhere with **Settings Global Search** (`Ctrl+F` or the header search icon) with live inline editing and keybind recording; hold right-click (or left-click) on **New** for the **Radial Ring** or **List** preset menu; press **`Q`** for **Quick Favorites**; toggle 3D particle **Paths** (`P`); reorder tools freely in the left column; rebind mouse & keyboard controls; scale the panel (`70%–200%`); and switch between **Dark** (with custom tint), **Studio**, and **Light** themes. Clear plain-English tooltips and theme-reactive empty states keep every tool easy to learn.

Free. Open source (MIT). No license keys, telemetry, or subscriptions.

---

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/03-emitter.png" alt="Prometheus FX Emitter timeline with Streams, Bursts, Repeat modes and Fade out / Vanish"></td>
    <td width="50%"><img src="docs/screenshots/02-texture.png" alt="Prometheus FX Texture inspector with zoom, flipbook controls, Recent and From Disk"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Emitter Timeline:</b> Layer up to 8 Streams and 8 Bursts with Fixed / Between / Either randomization and live preview.</sub></td>
    <td align="center"><sub><b>Texture Inspector:</b> Inspect textures at 1:1, preview flipbooks in motion, check RGBA channels, or test local files from disk.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/04-selection.png" alt="Prometheus FX Selection card and Group Edit bar for multiple ParticleEmitters"></td>
    <td width="50%"><img src="docs/screenshots/05-workspace.png" alt="Prometheus FX docked inside Roblox Studio alongside Explorer, Properties and a live 3D scene"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Group Editing &amp; Solo:</b> Edit every selected emitter together, inspect differences, or Solo one layer instantly.</sub></td>
    <td align="center"><sub><b>Docked Studio Workspace:</b> Keep your 3D viewport, Explorer, and Properties visible while shaping effects live.</sub></td>
  </tr>
</table>

---

## Install

### Option 1 — Roblox Creator Store (1 Click, Recommended)

1. Open [**Prometheus FX on the Roblox Creator Store**](https://create.roblox.com/store/asset/104544525345678) and click **Get Plugin** (Free).
2. Open **Roblox Studio** → **Plugins** tab → click **Prometheus FX → Editor**.

### Option 2 — Manual 1-File Install (`PrometheusFX.rbxm`, 10 Seconds)

You only need **one file** (`PrometheusFX.rbxm` or `PrometheusFX-1.2.0.rbxm`). It contains the entire Studio plugin and the bundled `PFX` game runtime (`v33`).

1. Download **`PrometheusFX.rbxm`** from the [**Latest Release**](https://github.com/HappyWizardRTFX/prometheus-fx/releases/latest) *(optionally verify its checksum against `SHA256SUMS.txt`)*.
2. Open **Roblox Studio** → go to the **Plugins** tab → click **Plugins Folder** *(this opens `%LOCALAPPDATA%\Roblox\Plugins` on Windows or `~/Documents/Roblox/Plugins` on macOS)*.
3. Drop **`PrometheusFX.rbxm`** into that folder and restart Roblox Studio.
4. Click **Prometheus FX → Editor** in the **Plugins** tab.

> **Updating later:** if installed from the Creator Store, updates arrive automatically in Studio's **Manage Plugins**. For manual installs, close Roblox Studio, replace `PrometheusFX.rbxm` in the Plugins Folder, and reopen Studio. Your saved curves, presets, and settings are preserved automatically. If a place already contains the PFX game script, open **Emitter → In game** and click **Update script** to bring it to `v33`.

---

## Quick Start

1. **Create an effect:** Click **New** (bottom of the left rail) → choose **Full effect** (`Part + Attachment + ParticleEmitter`), or select any existing `ParticleEmitter` in Explorer.
2. **Shape curves & color:** Switch between **Size**, **Transparency**, **Squash**, and **Color** tabs. Double-click or `Ctrl+Click` the curve line to add keys, drag handles with `Tangents` enabled, or hold **Middle Mouse Button** over any numeric field to use the Value Ladder.
3. **Time streams & bursts:** Open the **Emitter** tab, choose **Stream**, **Burst**, or **Both**, add extra Streams or Bursts (`+ Add another`), and click **Emit** or **Loop** to preview live in Studio.
4. **Play schedules in-game:** If your emitter uses bursts, timed streams, multiple streams, or `Between`/`Either` randomization, open **Emitter → In game (`</>`)** → click **Add script** (this installs the lightweight local `PFX` runtime into `ReplicatedStorage` and `StarterPlayerScripts` — zero remote calls). Set playback to **Automatically** (`PFXAutoPlay` tag) or copy the generated Luau snippet:

```luau
-- LocalScript (client-side)
local PFX = require(game:GetService("ReplicatedStorage"):WaitForChild("PFX", 10))

-- Play an emitter or container in place (returns a handle)
local handle = PFX.play(workspace.MyEffect)

-- Or spawn a template copy at a CFrame / Attachment / BasePart
local spawned = PFX.spawn(template, CFrame.new(0, 5, 0))

-- Optional stop modes: "Complete" (fade out naturally) or "Kill" (clear immediately)
handle.stop("Complete")
```

---

## Default Keyboard & Mouse Controls

The most used ones are below. [All keys and mouse actions](docs/guide/controls.md) are in the guide. You can change most of them in **Settings → Keys** and **Settings → Mouse**.

| Action | Default Binding |
| --- | --- |
| Open Quick Favorites | `Q` |
| Fit all / Fit selection | `S` / `Shift+S` |
| Key modes: Smooth / Broken / Linear / Step | `Shift+Q` / `Shift+W` / `Shift+E` / `Shift+R` |
| Toggle Tangents / Normalize 0..1 | `Shift+F` / `Shift+N` |
| Emit selection / Toggle 3D Paths | `/` / `P` |
| Solo all emitters / Restore emitters | `Ctrl+Alt+S` / `Ctrl+Alt+Shift+S` |
| Add key on curve / Delete selected keys | `Ctrl+LMB` (or double-click) / `Ctrl+RMB` |
| Axis lock / Match neighbor height / Temporary Snap | Hold `Shift` / `Alt` / `Ctrl` while dragging |
| Value Ladder (precision scrub) | Hold `MMB` on any numeric field |
| Small / big steps on a number | `Ctrl` + scroll / `Shift` + scroll |
| Reset numeric field to default | `RMB` on field name |
| Select a row of From Disk images / add one | `Shift+LMB` / `Ctrl+LMB` |
| New effect Ring / List menu | `LMB` / Hold `RMB` on **New** (configurable) |

---

## Documentation for AI / LLM Analysis

Want to inspect how every feature works under the hood, fork a subsystem, or feed Prometheus FX to an AI coding assistant (ChatGPT, Claude, Gemini, Cursor, Codex)?

- **[`docs/AI_REFERENCE.md`](docs/AI_REFERENCE.md)** — **Complete Code-Level Technical Reference (AI & Human Handbook).** A compact, single-file engineering spec written directly from the Luau source code: exact math for `Fixed` / `Between` / `Either` spawn rate and Lifetime arbitration, `Hold` slot integration, `Stream 1..8` & `Burst 1..8` scheduling, weighted cubic Bezier compilation, Envelope bounds, `ColorChroma` hue memory, RGBA + Universal Alpha fallback, Group/Solo leases, every Roblox attribute/tag, and a complete source module map.
- **[`llms.txt`](llms.txt)** — Machine-readable entry index for AI agents and crawlers.

---

## Build from Source (Developers Only)

> **Just want to install the plugin?** You do **not** need Rojo or any build tools — install it in 1 click from the [**Roblox Creator Store**](https://create.roblox.com/store/asset/104544525345678) or download **`PrometheusFX.rbxm`** from the [**Latest Release**](https://github.com/HappyWizardRTFX/prometheus-fx/releases/latest) (see [Install](#install)).

This section is only for contributors who want to edit the Luau source code and re-package `.rbxm` locally. Prometheus FX is pure Luau with zero third-party runtime dependencies; you only need [Rojo](https://rojo.space/) (`7.7.1`, pinned in [`rokit.toml`](rokit.toml)):

| Task | Command |
| --- | --- |
| Install pinned Rojo via Rokit | `rokit install` |
| Build the Studio plugin (`PrometheusFX.rbxm`) | `rojo build plugin.project.json -o PrometheusFX.rbxm` |
| Build standalone `PFX` client runtime (`PFX.rbxm`) | `rojo build runtime.project.json -o PFX.rbxm` |

---

## Community & Links

- **Roblox Creator Store:** https://create.roblox.com/store/asset/104544525345678
- **Full Tour Video:** https://youtu.be/ERHXZRmzxL8
- **Discord:** https://discord.com/invite/CFetBqyBqG
- **YouTube:** https://www.youtube.com/@HappyWizardRTFX
- **Release Notes:** [`RELEASE_NOTES.md`](RELEASE_NOTES.md)
- **Made by:** HappyWizardRTFX, with the help of Codex / ChatGPT (OpenAI), Claude (Anthropic) and Antigravity (Google)
- **License:** [MIT](LICENSE) · Third-party Unicode data notices in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)
