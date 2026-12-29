# Emitter, groups and the game

[← Color and texture](color-and-texture.md) · [All keys and mouse actions →](controls.md)

**On this page:** [Stream and burst](#stream-or-burst) · [Random numbers](#one-number-a-range-or-two-numbers) · [Timing](#set-the-timing) · [In your game](#play-it-in-your-game) · [Several emitters](#edit-several-emitters-together) · [Solo](#see-one-part-alone)

## Stream or burst

Open the page **Emitter**.

![Stream, Burst and Both](stream-and-burst.gif)

- **Stream** makes particles all the time. Good for smoke and fire.
- **Burst** makes many at one moment. Good for hits and explosions.
- **Both** does the two together.

Press **Emit** to play the effect from the beginning. **Loop** plays it again and again.

## One number, a range or two numbers

Click the small button next to a number to choose how it works. The film shows **Particle life**: how many seconds a particle lives.

![Particle life with one number, with Between and with Either](between-and-either.gif)

| Type | What you get | Example |
|---|---|---|
| **Fixed** | always the same number | every particle lives 1 second |
| **Between** | any number from a range | from 0.5 to 2.5 seconds |
| **Either** | one of two exact numbers | 0.5 or 2.5 seconds, nothing between |

With **Either**, drag the split to choose how often each number comes.

## Set the timing

![A burst that waits, then repeats](timing.gif)

- **Start after**: wait this many seconds first.
- **Forever, Once, Repeat**: how often it plays. **Repeat** also asks how many **Times** and **Every** how many seconds.
- **Add another**: more streams and bursts in one effect, up to 8 of each.

The timeline at the top shows when everything happens.

## Play it in your game

Roblox plays a simple endless stream without help. Bursts, delays and repeats need a small script that the plugin adds for you.

![The button for the game, Add script and the ready code](play-in-game.gif)

1. Press **`</>`** on the page **Emitter**.
2. Press **Add script**. You do this once for each place.
3. Choose **Automatically** to start the effect with the game, or **From my code** to start it from your own script. The code is ready to copy.

## Edit several emitters together

An explosion often has several emitters. Select them all in Explorer.

![Three emitters get one gradient](edit-together.gif)

Double-click a row in the list. Now every change goes to all of them.

## See one part alone

Click **Solo** in the left column. Only the selected emitter plays.

![Solo plays one effect, a right-click plays all again](solo.gif)

Right-click **Solo** and all of them play again.

---

Next: [All keys and mouse actions →](controls.md)
