# Prometheus FX: the illustrated guide

Learn the plugin in six short pages. Every main function has a small film of the real panel.

| Page | You learn to |
|---|---|
| **Start here** (this page) | make an effect and find your way around the panel |
| [Curves](guide/curves.md) | change a particle while it lives |
| [Exact values](guide/exact-values.md) | move a key exactly, type numbers and math |
| [Color and texture](guide/color-and-texture.md) | color an effect, use your own pictures |
| [Emitter, groups and the game](guide/emitter.md) | make bursts, set the timing, edit several emitters, play it in your game |
| [All keys and mouse actions](guide/controls.md) | look something up, change a shortcut, fix a problem |

You can try everything safely: <kbd>Ctrl</kbd> + <kbd>Z</kbd> takes the last change back. Not installed yet? See [Install](../README.md#install).

## Make your first effect

1. Open the panel: **Plugins** tab → **Prometheus FX** → **Editor**.
2. Click **New** at the bottom of the left column.
3. Choose **Classic**.

![New, then Classic: a new effect appears in the scene](guide/first-effect.gif)

The effect plays at once and is already selected, so you can start to change it. Do you already have an effect? Select its `ParticleEmitter` in Explorer and the panel shows it.

<details>
<summary><b>Make the same cone of arrows as in the films</b></summary>

Arrows show well where every particle flies. Set these values in the Studio **Properties** window:

| Property | Value |
|---|---|
| `SpreadAngle` | `25, 25` |
| `Orientation` | `VelocityParallel` |
| `Rotation` | `-90` |

</details>

## The three pages

The buttons at the top of the left column open the pages.

![The pages Curves, Emitter and Texture](guide/pages.gif)

| Page | The question it answers |
|---|---|
| **Curves** | How does a particle change while it lives? |
| **Emitter** | When do particles appear, and how many? |
| **Texture** | What picture does a particle have? |

## What a curve can change

The page **Curves** has four tabs.

![Size, Transparency, Squash and Color](guide/four-properties.gif)

- **Size**: how big the particle is.
- **Transparency**: how see-through it is. 0 is solid, 1 is invisible.
- **Squash**: wide and flat, or tall and thin.
- **Color**: one color or many.

## Words used in this guide

| Word | Meaning |
|---|---|
| **Emitter** | A Roblox `ParticleEmitter`. It makes particles. |
| **Particle** | One picture that appears, lives for a short time and disappears. |
| **Curve** | The line that says how a value changes. Left is the start of a particle's life, right is the end. |
| **Key** | A point on the curve that you can move. |
| **Preset** | A ready-made curve, gradient or effect. |

---

Next: [Curves →](guide/curves.md)
