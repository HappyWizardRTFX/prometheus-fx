--!strict
-- Color and lighting commands of the quick menu.
local Confirm = require(script.Parent.Parent.ui.ConfirmDialog)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local FavoriteActions = require(script.Parent.Parent.studio.FavoriteActions)
local Context = require(script.Parent.Context)

local ColorCommands = {}

-- Adds the color commands.
function ColorCommands.register(app: Context.Context)
	local commands = app.commands
	local colorContext = app.colorContext
	local controller = app.controller
	local favoriteTargets = app.favoriteTargets

	local function plainTarget(): ({ ParticleEmitter }?, string?)
		local targets, reason = favoriteTargets(false)
		if not targets or #targets ~= 1 or app.spawnBinding.target ~= targets[1] then
			return nil, reason or "Select one emitter."
		end

		if not app.spawnBinding.controlled or app.spawnBinding.readOnly then
			return nil, "The emitter has no editable PFX schedule."
		end

		return targets
	end

	commands:register({
		id = "Emitter.BackToPlain",
		title = "Back to plain Roblox emitter",
		group = "Emitter",
		kind = "action",
		icon = "Reset",

		poll = function()
			local targets, reason = plainTarget()
			return targets ~= nil, reason
		end,

		run = function()
			local targets, reason = plainTarget()
			if not targets then
				return FavoriteActions.failure(reason)
			end

			local current = app.favoriteGuard(targets)
			local epoch, revision = app.spawnBinding.epoch, app.spawnBinding.revision
			local opened = Confirm.get(app.input).show(
				app.panelRoot,
				"Back to plain Roblox emitter?",
				"Removes delay, bursts and repeats. Ctrl+Z restores them.",
				"Use plain emitter",
				function(accepted)
					if not accepted then
						return true
					end

					if
						not current()
						or app.spawnBinding.epoch ~= epoch
						or app.spawnBinding.revision ~= revision
					then
						app.actionNotice.show("The emitter changed. Try again.", false, nil)
						return false
					end

					local ok = app.spawnBinding:backToPlain()
					app.renderPending = true
					return ok
				end,
				"Pointer"
			)

			return if opened then { status = "Opened" } else FavoriteActions.failure()
		end,
	})

	commands:register({
		id = "Color.Reset",
		title = "Reset to white",
		group = "Color",
		kind = "action",
		icon = "Reset",

		poll = function()
			local targets, reason = favoriteTargets(true)
			return targets ~= nil, reason
		end,

		run = function()
			return app.favorites.resetColor()
		end,
	})

	local function colorCommandReady(): (boolean, string?)
		local ok, reason = app.quickCurveContext()
		if not ok then
			return false, reason
		end

		if
			not controller.colorLighting
			or (app.definition.id ~= Definitions.Color.id and app.definition.id ~= Definitions.Brightness.id)
		then
			return false, "Open Color on a selected emitter."
		end

		return true, nil
	end

	commands:register({
		id = "Color.Mode",
		title = "Color mode",
		group = "Color",
		kind = "choice",
		options = {
			{ value = "Gradient", title = "Gradient", icon = "ColorTab" },
			{ value = "Brightness", title = "Brightness curve", icon = "CurveTab" },
		},
		poll = colorCommandReady,

		value = function()
			return if app.definition.id == Definitions.Brightness.id then "Brightness" else "Gradient"
		end,

		run = function(_, value)
			return (value == "Gradient" or value == "Brightness") and colorContext.choose(value)
		end,
	})

	for _, property in { "LightInfluence", "LightEmission" } do
		commands:register({
			id = "Color." .. property,
			title = if property == "LightInfluence" then "Light influence" else "Light emission",
			group = "Color",
			kind = "choice",
			options = { { value = 0, title = "0" }, { value = 1, title = "1" } },

			poll = function()
				if app.definition.id ~= Definitions.Brightness.id then
					return false, "Open Brightness curve first."
				end

				return colorCommandReady()
			end,

			value = function()
				local model = controller.colorLighting
				local actual = model and model.readLighting()
				if not actual then
					return nil
				end

				return if property == "LightInfluence" then actual.influence else actual.emission
			end,

			run = function(_, value)
				return (value == 0 or value == 1) and colorContext.change(property, value)
			end,
		})
	end

	commands:register({
		id = "Color.Shelf.Restore",
		title = "Reset shelf",
		group = "Color",
		kind = "action",
		icon = "ShelfReset",

		poll = function()
			if not app.widget.Enabled or app.compact then
				return false, "Open Prometheus FX"
			end

			app.ensureColor()
			return colorContext.gradient ~= nil and colorContext.gradient.shelf.canRestore(),
				"The shelf is already at its defaults."
		end,

		run = function()
			return colorContext.gradient ~= nil and colorContext.gradient.shelf.restoreBuiltins(true)
		end,
	})
end

return ColorCommands
