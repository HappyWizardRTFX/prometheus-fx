# Curves

[← Start here](../GUIDE.md) · [Exact values →](exact-values.md)

The graph shows one value during the life of a particle. Left is the start, right is the end. Higher means more.

**On this page:** [Add a key](#add-a-key) · [Several keys](#work-with-several-keys) · [Key shapes](#choose-the-shape-of-a-key) · [Random values](#give-every-particle-its-own-value) · [Presets](#use-ready-made-curves) · [Zoom](#look-around-the-graph)

## Add a key

Hold <kbd>Ctrl</kbd> and click the line. Then drag the new key.

![Ctrl and click adds a key, dragging it changes the curve](add-a-key.gif)

Up and down changes the value. Left and right changes the moment. The thin lines on the key are its handles: drag them to bend the curve. **To delete a key**, right-click it.

## Work with several keys

Drag a box around the keys. Then drag one of them and all move together.

![A box selects two keys, they move and are deleted together](several-keys.gif)

Hold <kbd>Ctrl</kbd> and right-click the graph to delete all selected keys. <kbd>Shift</kbd> + click adds a key to the selection.

## Choose the shape of a key

Select a key, then click a shape under the graph.

![Linear, Step, Smooth, Broken and Tangents](key-shapes.gif)

| Shape | What the line does | Good for |
|---|---|---|
| **Smooth** | goes through the key in a soft arc | most effects |
| **Broken** | each side bends on its own | sharp tips |
| **Linear** | runs straight from key to key | even changes |
| **Step** | stays, then jumps at the next key | blinking |
| **Tangents** | gets long handles you can pull | wide tops, fast starts |

## Give every particle its own value

Select a key and drag its upright handle. A band appears around the line. It is called the **envelope**.

![The upright handle opens a band and the particles get different sizes](random-values.gif)

Every particle takes a random value inside the band. You can also type the width in **Envelope** under the graph.

## Use ready-made curves

Click a picture in the bar above the graph.

![A preset, the same preset reversed, and a saved one](curve-presets.gif)

- **Right-click a preset**: the same shape from the end to the start.
- **Right-click the empty space of the bar**, then **Save curve**: your own curve becomes a preset.
- **<kbd>Alt</kbd> + click a preset**: the envelope stays. A normal click removes it.

## Look around the graph

![Scroll to zoom, right-drag to move the view, S to see everything](look-around.gif)

Scroll to zoom. Drag empty space with the right button to move the view. Press <kbd>S</kbd> to see the whole curve again. The curve itself does not change.

---

Next: [Exact values →](exact-values.md)
