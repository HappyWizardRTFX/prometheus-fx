--!strict
-- Copies placed in the scene, the PFX runtime and the automatic game script.
local PanelScale = require(script.Parent.Parent.ui.PanelScale)
local Icons = require(script.Parent.Parent.ui.Icons)
local Gui = require(script.Parent.Parent.ui.Gui)
local SpawnCopies = require(script.Parent.Parent.studio.SpawnCopies)
local RuntimeInstaller = require(script.Parent.Parent.studio.RuntimeInstaller)
local Context = require(script.Parent.Context)

local Runtime = {}

-- Creates the runtime installer and the notice of the automatic game script.
function Runtime.create(app: Context.Context)
	local scope = app.scope
	local preferences = app.preferences
	local overlays = app.overlays
	local input = app.input

	app.copies = SpawnCopies.new(app.isolation.enroll)

	app.runtimeController = RuntimeInstaller.new({
		bundle = script.Parent.Parent.Runtime,

		before = function()
			input:finish(false)
			return app.settleCurves() and (not app.spawnEditor or app.spawnEditor.settle())
		end,

		changed = function()
			app.renderPending = true
		end,
	})

	app.autoScript = nil
	local autoToast = Gui.frame(overlays, {
		Name = "GameScriptNotice",
		Visible = false,
		Position = UDim2.new(0, 6, 1, -48),
		Size = UDim2.new(1, -12, 0, 41),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		ZIndex = 121,
	})
	Gui.corner(autoToast, 6)

	local toastIcon = Icons.mount(autoToast, "GameScriptAuto", Gui.colors.muted, 16)
	toastIcon.Position = UDim2.new(0, 12, 0.5, 0)

	local autoText = Gui.label(autoToast, {
		Name = "Message",
		Text = "",
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		Position = UDim2.fromOffset(23, 0),
		Size = UDim2.new(1, -85, 1, 0),
		ZIndex = 122,
	})

	local autoUndo = Gui.button(autoToast, "Undo", {
		Position = UDim2.new(1, -58, 0.5, -11),
		Size = UDim2.fromOffset(50, 22),
		BackgroundTransparency = 1,
		TextColor3 = Gui.colors.accent,
		ZIndex = 122,
	})

	local toastWidth, lastToast, lastUndo = -1, "", false

	local function layoutScriptToast()
		if not autoToast.Visible then
			return
		end

		local left = if app.compact or app.panelUi.smallLayout then 0 else preferences.railWidth
		local bottom = if app.isolationBanner.Visible then 36 else 0
		local width = math.max(1, PanelScale.logicalSize(overlays).X - left - 12)
		if width ~= toastWidth or autoText.Text ~= lastToast or autoUndo.Visible ~= lastUndo then
			toastWidth, lastToast, lastUndo = width, autoText.Text, autoUndo.Visible
			local stacked = lastUndo and width < 170
			local actionWidth = if lastUndo and not stacked then 48 else 0
			local textWidth = math.max(1, width - 48 - actionWidth)
			local textHeight = math.max(
				22,
				game:GetService("TextService")
					:GetTextSize(lastToast, autoText.TextSize, autoText.Font, Vector2.new(textWidth, 4096)).Y
			)
			local height = textHeight + 16 + (if stacked then 26 else 0)
			autoToast.Size = UDim2.fromOffset(width, height)

			toastIcon.Position = UDim2.fromOffset(20, 8 + textHeight / 2)
			autoText.Position, autoText.Size =
				UDim2.fromOffset(36, 8), UDim2.fromOffset(textWidth, textHeight)

			autoUndo.Size = UDim2.fromOffset(40, 22)
			autoUndo.Position = UDim2.new(1, -52, 0, if stacked then height - 30 else (height - 22) / 2)
		end

		autoToast.Position = UDim2.new(0, left + 6, 1, -bottom - autoToast.Size.Y.Offset - 6)
	end
	app.layoutScriptToast = layoutScriptToast

	local toastGeneration = 0
	local function clearScriptToast()
		toastGeneration += 1
		autoToast.Visible = false
	end
	app.clearScriptToast = clearScriptToast

	local function showScriptToast(message: string, undo: boolean)
		if app.cleaned or app.compact or not app.widget.Enabled then
			return
		end

		toastGeneration += 1
		local stamp = toastGeneration
		autoText.Text = message
		autoUndo.Visible = undo
		autoToast.Visible = true
		layoutScriptToast()

		app.renderPending = true
		task.delay(6, function()
			if not app.cleaned and stamp == toastGeneration then
				autoToast.Visible = false
			end
		end)
	end
	app.showScriptToast = showScriptToast

	app.autoScript = require(script.Parent.Parent.studio.AutoGameScript).new(
		game,
		app.runtimeController,
		function()
			return input.active or app.spawnBinding.operation ~= nil
		end,
		showScriptToast,
		false,
		function()
			app.renderPending = true
		end
	)
	scope:addCleanup(app.autoScript.close)

	scope:track(autoUndo.Activated:Connect(function()
		clearScriptToast()
		app.autoScript.undo()
	end))

	if preferences.autoGameScript then
		task.defer(function()
			-- The setting may have been switched off since the panel was created.
			if not app.cleaned and preferences.autoGameScript then
				app.autoScript.set(true, true)
			end
		end)
	end
end

return Runtime
