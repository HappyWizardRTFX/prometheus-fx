# Exact values

[← Curves](curves.md) · [Color and texture →](color-and-texture.md)

**On this page:** [Shift, Alt, Ctrl](#move-a-key-exactly) · [Math](#type-a-number-or-math) · [Value ladder](#change-a-number-with-the-mouse)

## Move a key exactly

Hold one of these keys while you drag.

![Shift keeps the direction, Alt finds the same height, Ctrl follows the grid](hold-while-dragging.gif)

| Hold | The key |
|---|---|
| <kbd>Shift</kbd> | moves only up and down, or only sideways |
| <kbd>Alt</kbd> | sticks to the height of another key |
| <kbd>Ctrl</kbd> | jumps along the grid |

## Type a number or math

Click a number, type, and press <kbd>Enter</kbd>. Math works too.

![Typing *3, /2 and +0.5 in the field Value](type-math.gif)

| Type this | When the field shows 4, you get |
|---|---|
| `7` | 7 |
| `*2` | 8 |
| `/4` | 1 |
| `+0.5` | 4.5 |
| `--3` | 1 (this takes 3 away) |
| `-3` | −3 (this is the new number) |

<details>
<summary><b>More math</b></summary>

| Type this | When the field shows 4, you get | Why |
|---|---|---|
| `=1/4` | 0.25 | `=` forgets the old number |
| `(2+3)*2` | 10 | the part in brackets goes first |
| `x*1.5` | 6 | `x` is the number in the field |
| `^2` or `**2` | 16 | 4 times 4 |
| `%3` | 1 | what is left after 4 / 3 |
| `max(x, 5)` | 5 | the bigger of the two |
| `min(x, 1)` | 1 | the smaller of the two |
| `clamp(x, 0, 1)` | 1 | not below 0 and not above 1 |
| `round(x/3)` | 1 | the nearest whole number |
| `sqrt(x)` | 2 | square root |
| `0,5` | 0.5 | a comma works like a point |

`abs`, `floor`, `ceil`, `pow`, `pi` and `e` work too. If the plugin cannot read the text, the old number stays.

</details>

## Change a number with the mouse

Hold the **middle mouse button** on a number. The value ladder opens.

![The value ladder: up and down chooses the step, sideways changes the number](value-ladder.gif)

Move up or down to choose a step, for example 1, 0.1 or 0.01. Then move left or right to change the number. This works in number fields on every page. For a quick change you can also scroll over a number.

---

Next: [Color and texture →](color-and-texture.md)
