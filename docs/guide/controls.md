# All keys and mouse actions

[← Emitter, groups and the game](emitter.md) · [Start here](../GUIDE.md)

**On this page:** [Quick Favorites](#keep-your-tools-close) · [Paths](#see-where-particles-fly) · [Theme](#change-the-look) · [Shortcuts](#change-a-shortcut) · [Keyboard](#keyboard) · [Mouse](#mouse) · [Problems](#if-something-looks-wrong)

## Keep your tools close

Hold <kbd>Shift</kbd> and right-click a button, then choose **Add to Quick Favorites**. Press <kbd>Q</kbd> over the panel to open your list.

![A button is added to Quick Favorites and used from the list](quick-favorites.gif)

## See where particles fly

Click **Paths** in the left column or press <kbd>P</kbd>.

![Lines in the scene show the way of the particles](paths.gif)

## Change the look

Open **Settings → Theme**. You can choose a dark theme, a light one or the colors of Studio, and your own highlight color.

![Another highlight color and the light theme](theme.gif)

## Change a shortcut

Open **Settings → Keys**, click a key and press the new one.

![A new key for a command](change-a-shortcut.gif)

## Keyboard

Keep the mouse over the panel when you press a key.

| Press | What happens |
|---|---|
| <kbd>S</kbd> | Show the whole curve |
| <kbd>Shift</kbd> + <kbd>S</kbd> | Show the selected keys |
| <kbd>Shift</kbd> + <kbd>Q</kbd> | Smooth |
| <kbd>Shift</kbd> + <kbd>W</kbd> | Broken |
| <kbd>Shift</kbd> + <kbd>E</kbd> | Linear |
| <kbd>Shift</kbd> + <kbd>R</kbd> | Step |
| <kbd>Shift</kbd> + <kbd>F</kbd> | Tangents |
| <kbd>Shift</kbd> + <kbd>N</kbd> | Fit values between 0 and 1 |
| <kbd>/</kbd> | Play the selected emitters |
| <kbd>P</kbd> | Show or hide particle paths |
| <kbd>Q</kbd> | Open Quick Favorites |
| <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>S</kbd> | Solo on or off |
| <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>Shift</kbd> + <kbd>S</kbd> | Unmute all emitters |
| <kbd>Ctrl</kbd> + <kbd>F</kbd> | Search in Settings |
| <kbd>Ctrl</kbd> + <kbd>Z</kbd> | Take back the last change |

## Mouse

Click a line to open its table.

<details>
<summary><b>Curves: keys and handles</b></summary>

| Do this | What happens |
|---|---|
| <kbd>Ctrl</kbd> + click the line | **Add a key.** A <b>double-click</b> on the line does the same. The curve keeps its shape. |
| Click · drag | **Select or move a key.** Left and right changes the time. Up and down changes the value. All selected keys move together. |
| <kbd>Shift</kbd> + click, or <kbd>Shift</kbd> + drag a box | **Add keys to the selection.** The keys you selected before stay selected. |
| <kbd>Ctrl</kbd> + click a key | **Add or take out one key.** The other keys stay as they are. |
| Drag on empty space | **Select with a box.** Every key inside the box is selected. |
| Right-click a key | **Delete a key.** Only this key is deleted, also when more keys are selected. |
| <kbd>Ctrl</kbd> + right-click the graph | **Delete all selected keys.** If every key is selected, the first one stays, so the curve still has a value. |
| <kbd>Shift</kbd> + drag a key | **Move in one direction.** Only sideways or only up and down. The direction you move first is used. Let go of Shift to move freely. |
| <kbd>Alt</kbd> + drag a key | **Same height as another key.** Near the height of another key, your key sticks to exactly the same value. |
| <kbd>Ctrl</kbd> + drag a key | **Use the grid for one drag.** The key jumps along the grid lines. If Snap is already on, Ctrl turns it off for this drag. |
| Right-click the magnet | **Choose the grid step.** A normal click on the magnet turns Snap on or off. |
| Middle-click a key | **Shape menu next to the key.** The same shapes are in the bar under the graph. |
| Drag a handle of a selected key | **Bend the curve.** The side handles bend the line. The upright handle changes the envelope. |
| <kbd>Shift</kbd> + <kbd>Q</kbd> | **Smooth.** The line goes through the key in a soft arc. |
| <kbd>Shift</kbd> + <kbd>W</kbd> | **Broken.** The left and right sides bend on their own. Good for sharp tips. |
| <kbd>Shift</kbd> + <kbd>E</kbd> | **Linear.** Straight lines between keys. |
| <kbd>Shift</kbd> + <kbd>R</kbd> | **Step.** The value stays the same until the next key, then jumps. Good for blinking. |
| <kbd>Shift</kbd> + <kbd>F</kbd> | **Tangents.** Long handles. Use them for wide tops and fast starts. |

</details>

<details>
<summary><b>Curves: view and presets</b></summary>

| Do this | What happens |
|---|---|
| Scroll over the graph | **Zoom.** The view zooms around the mouse pointer. |
| Right-drag on empty space | **Move the view.** Only the view moves. The curve does not change. |
| <kbd>S</kbd> | **Show the whole curve.** Press it when you cannot find the curve. |
| <kbd>Shift</kbd> + <kbd>S</kbd> | **Show the selected keys.** Zooms in on them for small changes. |
| <kbd>Shift</kbd> + <kbd>N</kbd> | **Fit values between 0 and 1.** The shape stays the same. The lowest point becomes 0 and the highest becomes 1. |
| Click a preset | **Use a preset.** Your curve takes this shape. |
| Right-click a preset | **Use it back to front.** The start and the end change places. |
| <kbd>Alt</kbd> + click a preset | **Keep the envelope.** Without Alt the preset removes the envelope. |
| Right-click the empty space in the bar, then **Save curve** | **Save your curve.** It becomes a new preset. |
| <kbd>Ctrl</kbd> + drag a preset | **Change the order.** |
| Middle-click a preset, then Remove | **Remove a preset.** A basic preset can come back. Your own preset cannot. |
| Middle-click the empty space in the bar | **Bring back the basic presets.** |

</details>

<details>
<summary><b>Number fields, on every page</b></summary>

| Do this | What happens |
|---|---|
| Drag left or right | **Drag a number.** A click without moving lets you type. |
| Scroll over a number | **Use the wheel.** One step for each notch. |
| <kbd>Ctrl</kbd> + scroll | **Small steps.** Ten times smaller. |
| <kbd>Shift</kbd> + scroll | **Big steps.** Ten times bigger. |
| <kbd>Shift</kbd> + drag Time, Value or Envelope | **Faster drag under the graph.** Ten times faster. |
| <kbd>Alt</kbd> + scroll | **Move both numbers of a range.** Both numbers change by the same amount. Without Alt only one changes. |
| Double-click | **Select the number.** Then type a new one. |
| Right-click inside the field | **Select the whole value.** Works for any text in the field. |
| Right-click the name above the number | **Back to the default.** Works when the value was changed. The name is then colored. |

</details>

<details>
<summary><b>Color</b></summary>

| Do this | What happens |
|---|---|
| <kbd>Ctrl</kbd> + click the bar, or double-click | **Add a stop.** The new stop has the color that was already there. |
| Drag a stop | **Move a stop.** The color comes earlier or later. |
| Double-click a stop | **Choose a color.** The color picker opens. |
| Right-click a stop | **Delete a stop.** If several stops are selected, all of them are deleted. |
| <kbd>Shift</kbd> + click stops | **Select several stops.** Then drag them together. |
| <kbd>Alt</kbd> + drag a stop | **Copy a stop.** The first stop stays in its place. |
| Middle-drag a stop up or down | **Lighter or darker.** Red stays red. Only the lightness changes. |
| <kbd>Shift</kbd> + double-click the bar | **Add your last color.** The new stop gets the color you picked last. |
| <kbd>Ctrl</kbd> + <kbd>Shift</kbd> + click the bar | **The same with one click.** |
| In the color picker: drag on the strip, then in the square | **Pick a color.** The strip chooses the color. The square chooses how strong and how bright it is. |
| Click outside the color picker | **Keep the new color.** A right-click outside gives the stop its old color back. |
| Click a saved color | **Use it.** Drag it to change its place. |
| Right-click the trash button | **Empty the saved colors.** Your gradients stay the same. |
| Click a gradient | **Use it.** |
| Right-click a gradient | **Use it back to front.** The last color comes first. |
| Drag a gradient | **Move it.** Drop it on a tab to move it into that category. |
| Middle-click a gradient | **Hide it.** It is not deleted. Click the hidden chip to see it and middle-click it to bring it back. |
| Right-click a tab over the gradients | **Rename the category.** <kbd>Enter</kbd> keeps the name, <kbd>Esc</kbd> cancels. |
| <kbd>Ctrl</kbd> + drag a tab over the gradients | **Move the category.** |

</details>

<details>
<summary><b>Texture</b></summary>

| Do this | What happens |
|---|---|
| <kbd>Shift</kbd> + click an image under From Disk | **Select a row of images.** Everything between the first and the last image is selected. The last one has the thicker frame. |
| <kbd>Ctrl</kbd> + click an image under From Disk | **Add or take out one.** |
| Right-click an image under From Disk | **Remove it from the list.** Emitters that already use it keep it. |
| Scroll over the preview | **Zoom the texture.** This changes only the view. |
| Middle-drag the preview | **Move a zoomed texture.** |
| Right-click the ID field | **Select the whole ID.** Then copy it or paste another one. |
| Right-click a picture under Recent | **Look at it.** Your emitter does not change. |
| Middle-click a picture under Recent | **Remove it from Recent.** |

</details>

<details>
<summary><b>Emitter</b></summary>

| Do this | What happens |
|---|---|
| Drag the split of <b>Either</b> | **Change the chance.** The left part is for the first number, the right part for the second. |
| Right-click Emit | **Play the neighbors too.** Plays every emitter inside the same Part or Attachment. |
| <kbd>/</kbd> | **Play from the keyboard.** Keep the mouse over the panel. |

</details>

<details>
<summary><b>Several emitters and Solo</b></summary>

| Do this | What happens |
|---|---|
| Click a row | **Select an emitter in the list.** <kbd>Shift</kbd> + click selects several rows. A click outside the card clears the selection. |
| Right-click a row | **Show its main numbers.** Right-click again to close them. Several rows can stay open. |
| Click Select in the left column | **Select the neighbors.** All emitters with the same parent. |
| <kbd>Shift</kbd> + click Select | **Select every emitter in the place.** If there are more than 2,000, the plugin asks first. |
| Click Solo · or <kbd>Shift</kbd> + click Solo | **Turn Solo on.** A click mutes every other emitter in the place. Shift + click mutes only the others in this effect. |
| Right-click Solo | **Play everything again.** Works in the whole place. |
| <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>S</kbd> | **Solo from the keyboard.** Press it again to turn Solo off. |
| <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>Shift</kbd> + <kbd>S</kbd> | **Unmute all emitters.** Use it if some emitters are still silent, for example after Studio closed by itself. |

</details>

<details>
<summary><b>New, Quick Favorites, Paths and sizes</b></summary>

| Do this | What happens |
|---|---|
| Click New | **Open the menu.** Icons at the top: what to create. Below: presets. |
| Hold the right button on New, slide, let go | **Create in one move.** Let go in the middle to cancel. Scroll to see more presets. |
| Middle-click New | **The same effect again.** Creates your current preset without a menu. |
| <kbd>Q</kbd> | **Open Quick Favorites.** Your own short list of tools. Keep the mouse over the panel. |
| <kbd>Shift</kbd> + right-click a button | **Put the button in Quick Favorites.** Then choose <b>Add to Quick Favorites</b>. |
| <kbd>Ctrl</kbd> + drag an icon | **Change the order.** Works in the left column and in Quick Favorites. |
| <kbd>P</kbd> | **Show the way particles fly.** The same as a click on <b>Paths</b>. |
| Right-click Paths | **Lines, thickness and color.** |
| <kbd>Ctrl</kbd> + scroll over empty space | **Make the panel bigger or smaller.** |
| <kbd>Ctrl</kbd> + middle-click empty space | **Normal panel size.** Back to 110 %. |
| <kbd>Ctrl</kbd> + drag the edge of the left column | **Make it wider.** Double-click the edge to reset it. |
| <kbd>Ctrl</kbd> + scroll in Settings | **Bigger text in Settings.** |
| <kbd>Ctrl</kbd> + right-click in Settings | **Normal Settings size.** Back to 100 %. |
| Drag the edge or corner of a window, such as Settings | **Resize the window.** |
| Drag the title of a window | **Move the window.** |

</details>

## If something looks wrong

| What you see | What to do |
|---|---|
| The curve is gone from the graph | Press <kbd>S</kbd>. |
| Only one emitter plays | Solo is on. Right-click **Solo**, or press <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>Shift</kbd> + <kbd>S</kbd>. |
| A burst works in Studio but not in the game | Open **Emitter → `</>`** and press **Add script**. |
| Upload is blocked | Creator Store install: click **Allow** (or enable **Asset Creation** in **Plugins → Manage Plugins**). Manual `.rbxm` install: turn on **Allow Local Plugins To Create Assets** in **Studio Settings → Advanced**. Then press **Retry Upload**. |
| A key jumps when you drag it | Snap is on. Click the magnet to turn it off. |
| A preset removed the envelope | Press <kbd>Ctrl</kbd> + <kbd>Z</kbd>, then hold <kbd>Alt</kbd> and click the preset again. |
| A keyboard shortcut does nothing | Move the mouse over the Prometheus FX panel first. |
| The panel is too big or too small | Hold <kbd>Ctrl</kbd> and scroll over empty space in the panel. |

Need more help? Ask on [Discord](https://discord.com/invite/CFetBqyBqG) or watch the [full tour video](https://youtu.be/ERHXZRmzxL8).
