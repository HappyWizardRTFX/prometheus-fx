--!strict
-- The header and the Game Script row.
local Action = require(script.Parent.Parent.ActionLease)
local Header = require(script.Parent.Parent.EmitterHeader)
local GameScriptRow = require(script.Parent.Parent.GameScriptRow)
local PageContext = require(script.Parent.PageContext)

local HeaderBar = {}

-- Creates the header.
function HeaderBar.create(page: PageContext.Context)
	local scope = page.scope
	local input = page.input
	local options = page.options
	local context = page.context
	local settle = page.settle
	local changed = page.changed
	local play = page.play

	page.header = Header.new(
		page.root,
		scope,
		input,
		context,
		function()
			return page.generation
		end,
		settle,
		{
			emit = function()
				play(false)
			end,

			group = function()
				play(true)
			end,

			stop = function()
				options.stop(false)
				changed()
			end,

			replay = function()
				if options.toggleReplay then
					options.toggleReplay()
				else
					options.setLive(not options.live())
				end

				changed()
			end,

			settings = function()
				if options.settings then
					options.settings()
				end
			end,

			gameCode = function()
				if page.popup.frame.Visible then
					page.popup.close()
				else
					page.openGameCode()
				end
			end,
		},
		options.hint
	)

	page.header.root.Position = UDim2.fromOffset(12, 8)
	page.header.root.Size = UDim2.new(1, -24, 0, 54)
	local gameRow = GameScriptRow.new(page.body)
	page.gameRow = gameRow
	local gameActions = {}
	page.gameActions = gameActions
	local function bindGame(name: string, button: TextButton, run: () -> ())
		gameActions[name] = Action.bind(
			button,
			scope,
			input,
			context,
			function()
				return page.generation
			end,
			settle,
			function()
				run()
				changed()
				return true
			end
		)

		require(script.Parent.Parent.Parent.editor.CommandRegistry).control(
			button,
			scope,
			"Emitter.Game." .. name,
			button.Text,
			"Emitter",
			nil,
			gameActions[name].invoke
		)
	end

	bindGame("add", gameRow.add, function()
		if not page.oneTarget() then
			return
		end

		local state = if options.runtimeState then options.runtimeState() else "Missing"
		if state == "Conflict" and options.revealConflict then
			options.revealConflict()
		elseif state == "Modified" then
			page.popup.open(true)
		else
			options.install()
		end
	end)

	options.hint(
		gameRow.add,
		"Adds the PFX game script once for this place: a ModuleScript in ReplicatedStorage and a LocalScript in StarterPlayerScripts."
	)
end

return HeaderBar
