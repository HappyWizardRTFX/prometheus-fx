--!strict
-- What the corner buttons do.
local RunService = game:GetService("RunService")
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Buttons = {}

-- Connects the corner buttons.
function Buttons.create(flip: Context.Context)
	local scope = flip.scope
	local ports = flip.ports
	local layout = flip.layout
	local play = flip.play
	local stop = flip.stop
	local closeMenu = flip.closeMenu
	local toggleMenu = flip.toggleMenu
	local quickPoll = flip.quickPoll
	local openForQuick = flip.openForQuick

	local function togglePlay(allowPending: boolean?): boolean
		if stop() then
			ports.place()
			return true
		end

		local content, ready = ports.source()
		if
			not flip.showing
			or flip.state.FlipbookLayout == Helpers.layouts.None
			or flip.columns * flip.rows <= 1
			or not content
			or not (ready or allowPending)
		then
			return false
		end

		closeMenu()
		flip.sheet.ImageContent = content
		flip.frame, flip.phase = 0, 0
		flip.heartbeat = RunService.Heartbeat:Connect(flip.advance)
		flip.positionFrame()
		flip.paint()

		ports.place()
		return true
	end
	flip.togglePlay = togglePlay

	layout:SetAttribute("Hint", "Flipbook grid. Right-click for Single.")
	play:SetAttribute("Hint", "Play flipbook")

	if ports.hint then
		ports.hint(layout, "Flipbook grid. Right-click for Single.")
		ports.hint(play, "Play flipbook")
	end

	scope:track(layout.Activated:Connect(toggleMenu))
	scope:track(play.Activated:Connect(function()
		togglePlay()
	end))

	Registry.control(
		layout,
		scope,
		"Texture.FlipbookLayout",
		"Flipbook grid",
		"Texture",
		"LayoutCards",
		function()
			return openForQuick() and toggleMenu()
		end,
		function()
			return quickPoll("Layout")
		end
	)

	Registry.control(
		play,
		scope,
		"Texture.FlipbookPlay",
		"Play or stop flipbook",
		"Texture",
		"Play",
		function()
			return openForQuick() and togglePlay(true)
		end,
		function()
			return quickPoll("Play")
		end
	)

	scope:addCleanup(function()
		flip.owner.closed = true
		closeMenu()
		stop()
	end)
end

return Buttons
