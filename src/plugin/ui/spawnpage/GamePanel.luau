--!strict
-- The panel about the Game Script.
local RunService = game:GetService("RunService")
local GameScriptNeed = require(script.Parent.Parent.Parent.studio.GameScriptNeed)
local Panel = require(script.Parent.Parent.InGamePanel)
local PageContext = require(script.Parent.PageContext)

local GamePanel = {}

-- Creates the panel.
function GamePanel.create(page: PageContext.Context)
	local binding = page.binding
	local options = page.options
	local changed = page.changed

	page.popup = Panel.new(
		page.root,
		page.scope,
		page.input,
		page.context,
		function()
			return page.generation
		end,
		page.overlayChanged,
		page.settle,
		function()
			local _, install = options.runtime()
			local runtime = if options.runtimeState then options.runtimeState() else "Missing"
			local review, diff, message = false, "", binding.message
			if options.review then
				review, diff, message = options.review()
			end

			local _, portableCount, portableDuration = GameScriptNeed.read(binding.target)

			return {
				light = options.light ~= nil and options.light(),
				code = options.code(),
				codeTarget = binding.target,
				diff = diff,
				message = message,
				runtime = runtime,
				install = install,
				portable = portableCount ~= nil or portableDuration ~= nil,
				autoPlay = binding.autoPlay,
				controlled = binding.controlled,
				readOnly = binding.readOnly or RunService:IsRunning(),
				review = review,
			}
		end,
		{
			install = options.install,

			autoPlay = function(value)
				binding:setAutoPlay(value)
				changed()
			end,

			plain = function()
				local ok = page.oneTarget() and binding:backToPlain()
				changed()
				return ok
			end,

			reveal = options.revealConflict,
		},
		page.header.buttons.gameCode,
		options.hint,
		options.inGameGeometry
	)
end

return GamePanel
