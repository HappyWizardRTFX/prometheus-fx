--!strict
-- The Emitter and Texture pages.
local Gui = require(script.Parent.Parent.Gui)
local Cards = require(script.Parent.Parent.SettingsCards)
local Context = require(script.Parent.Context)

local EmitterPage = {}

-- The layout of the Emitter page and its switches.
function EmitterPage.create(window: Context.Context)
	local toggle = window.toggle

	local opens = window.card("Emitter", "EmitterLayout", 119)
	Cards.label(opens, "Layout", 6)

	local opensHelp = Cards.label(opens, "Same settings, different look", 22)
	opensHelp.TextColor3, opensHelp.TextSize = Gui.colors.dim, 10
	Gui.textMinimum(opensHelp, 3)

	local layouts = Cards.choices(
		opens,
		window.scope,
		"EmitterLayout",
		{
			{ "Cards", "Cards" },
			{ "Stack", "Stack" },
		},
		46,
		function(value)
			window.invoke("EmitterLayout", value)
		end
	)
	window.layouts = layouts

	for _, button in layouts.buttons do
		button.Text = ""
		button.Size = UDim2.new(0.5, -12, 0, 63)
	end

	window.layoutPictures = require(script.Parent.Parent.SettingsLayoutPictures).new(layouts.buttons)

	toggle(
		"Texture",
		"TextureCopyLabel",
		"Label the temporary copy in the scene",
		"Show a label while trying on a texture",
		"Texture"
	)

	toggle(
		"Texture",
		"FlipbookSync",
		"Apply grid to the emitter",
		"Grid and speed in the Texture tab also change the emitter",
		"LayoutCards"
	)

	toggle("Emitter", "ShowTimeline", "Show timeline", "A picture of when particles appear", "TimelineView")
	toggle(
		"Emitter",
		"EffectTimer",
		"Show effect timer",
		"Seconds since Emit, while the preview plays",
		"Timer"
	)

	toggle(
		"Panel",
		"MutedInExplorer",
		"Show Solo in Explorer",
		"Renames muted emitters while Solo is on, so you can see them in Explorer. Off by default.",
		"EyeOff"
	)

	window.keyHint(window.buttons.MutedInExplorer, window.toggles.MutedInExplorer.hint.Text)
end

return EmitterPage
