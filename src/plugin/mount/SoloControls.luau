--!strict
-- Solo: the banner, the S button and the commands that mute other emitters.
local Selection = game:GetService("Selection")
local Input = require(script.Parent.Parent.ui.InputAdapter)
local Icons = require(script.Parent.Parent.ui.Icons)
local Gui = require(script.Parent.Parent.ui.Gui)
local Help = require(script.Parent.Parent.ui.HelpContent)
local EmitterIsolation = require(script.Parent.Parent.studio.EmitterIsolation)
local MutedBadges = require(script.Parent.Parent.studio.MutedBadges)
local Tokens = require(script.Parent.Parent.ui.DesignTokens)
local Context = require(script.Parent.Context)

local SoloControls = {}

-- A silent refusal looked like a broken button, so the notice says why.
local REFUSALS: { [string]: string } = {
	[EmitterIsolation.noOtherEmitters] = "Nothing to mute: every emitter here is selected",
}

-- Creates the Solo service and the banner shown while emitters are muted.
function SoloControls.createBanner(app: Context.Context)
	local preferences = app.preferences

	app.cleaned, app.pendingFit, app.pendingNormalize = false, false, false

	-- Refit after I let go (Off-screen / Stop): expand-only refit at gesture end.
	app.pendingRefit = false
	app.expectedEnabled = app.widget.Enabled
	app.reconcileQueued = false

	local isolation = EmitterIsolation.new(workspace, function()
		app.renderPending = true
	end, nil, { recoveryRoot = game, explorerNames = preferences.showMutedInExplorer })
	app.isolation = isolation

	app.badgeService = MutedBadges.new(workspace)
	local isolationBanner = Gui.frame(app.uiHost, {
		Name = "IsolationStatus",
		BackgroundColor3 = Gui.tint("selection", Tokens.colors.selFill),
		Position = UDim2.new(0, preferences.railWidth, 1, -36),
		Size = UDim2.new(1, -preferences.railWidth, 0, 36),
		Visible = false,
		ZIndex = 70,
	})
	app.isolationBanner = isolationBanner

	local isolationWarning = Gui.label(isolationBanner, {
		Name = "Warning",
		Text = "",
		Position = UDim2.fromOffset(74, 2),
		Size = UDim2.new(1, -82, 1, -4),
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		TextSize = 11,
		TextColor3 = Gui.colors.text,
		ZIndex = 71,
	})
	app.isolationWarning = isolationWarning

	app.bannerRestore = Gui.button(isolationBanner, "Restore", {
		Name = "Restore",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 4, 0.5, 0),
		Size = UDim2.fromOffset(66, 28),
		TextSize = 11,
		ZIndex = 71,
	})

	app.view.hint(isolationWarning, "Muted emitters")

	local selectSoloIssues = Gui.button(isolationBanner, "Select", {
		Name = "SelectIssues",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -4, 0.5, 0),
		Size = UDim2.fromOffset(48, 24),
		Visible = false,
		ZIndex = 71,
	})
	app.selectSoloIssues = selectSoloIssues

	app.scope:track(selectSoloIssues.Activated:Connect(function()
		local _, targets = isolation.issueInfo()
		if #targets > 0 then
			game:GetService("Selection"):Set(targets)
		end
	end))

	app.frameMetrics = {
		selectionEvents = 0,
		selectionHandlingMs = 0,
		frames = 0,
		lastMs = 0,
		renders = 0,
		settingsRenders = 0,
		graphRenders = 0,
		times = {} :: { number },
		callbackTimes = {} :: { number },
	}

	app.keyDiagnostics = function(): string
		return "Last key: none"
	end
end

-- The Solo commands, and exporting a copy without the marks of Solo.
function SoloControls.create(app: Context.Context)
	local actionNotice = app.actionNotice
	local input = app.input
	local isolation = app.isolation
	local bannerRestore = app.bannerRestore

	local function isolate(name: string): (boolean, string)
		if app.cleaned then
			return false, "The editor is closed."
		end

		-- Restore is an escape from temporary preview: cancel an unfinished gesture.
		-- Solo commits a deliberate edit first; Restore must also work with invalid drafts.
		input:finish(name == "RestoreEmitters")
		input:blur()
		local session = app.getSession()

		for _, field in app.inspector.fields do
			if
				name ~= "RestoreEmitters"
				and field.pending
				and session
				and field.owner == session
				and field.epoch == session.epoch
			then
				return false, "Resolve the current numeric input before changing emitter isolation."
			end
		end

		if session then
			session:settle()
		end

		local wasActive = isolation.active()
		local ok, err

		if name == "RestoreEmitters" then
			ok, err = isolation.restore()
		else
			ok, err = isolation.toggle(app.transport.groupRoots(), name == "SoloLocal", true)
		end

		-- Refusals that explain themselves beside the button and stay out of the graph.
		local selectPrompt = err == "Select emitters or a world object containing emitters."
			or err == EmitterIsolation.noOtherEmitters
		if not ok and session and not selectPrompt then
			session.message = err
			session:emit()
		end

		app.actionMessage = if ok or selectPrompt then "" else err
		local active = isolation.active()
		bannerRestore.Active = active

		if app.soloButton then
			local source = if app.quick and app.quick.actionPoint()
				then app.quick.actionPoint()
				else app.soloButton

			if ok and active then
				isolation.summary()
				local muted = isolation.mutedInfo()
				actionNotice.show(
					"Solo on: " .. isolation.playingCount() .. " play, " .. muted .. " muted",
					true,
					source
				)
			elseif ok and wasActive then
				actionNotice.show("Solo off", true, source)
			elseif not ok then
				actionNotice.show(REFUSALS[err] or err, false, source)
			end
		end

		app.renderPending = true
		return ok, err
	end
	app.isolate = isolate

	-- PluginAction and widget keyboard delivery can describe the same press.
	-- Mouse controls call isolate directly, so deliberate mouse toggles are unaffected.
	local keyboardResults: { [string]: { ok: boolean, message: string } } = {}
	app.keyboardResults = keyboardResults
	local function keyboardIsolation(name: string): (boolean, string)
		if name ~= "SoloGlobal" and name ~= "RestoreEmitters" then
			return false, "This shortcut is no longer available."
		end

		local previous = keyboardResults[name]
		if previous then
			return previous.ok, previous.message
		end

		keyboardResults[name] = { ok = true, message = "" }
		local ok, message = isolate(name)
		keyboardResults[name] = { ok = ok, message = message }

		return ok, message
	end
	app.keyboardIsolation = keyboardIsolation

	local function exportClean(): Instance?
		-- A persisted marker can arrive on an existing object without DescendantAdded.
		if not isolate("RestoreEmitters") then
			return nil
		end

		local copy, reason = app.controller:exportClean(function(emitter, property)
			return app.spawnPreview:authoredProperty(emitter, property)
		end, Selection:Get())
		if not copy then
			actionNotice.show(reason or "Could not make a copy.", false, app.settings.buttons.Export)
		end

		return copy
	end
	app.exportClean = exportClean

	app.scope:track(bannerRestore.Activated:Connect(function()
		isolate("RestoreEmitters")
	end))
end

-- The S button of the button column.
function SoloControls.createButton(app: Context.Context)
	local scope = app.scope
	local preferences = app.preferences
	local rail = app.rail
	local input = app.input
	local isolate = app.isolate

	app.soloButton = Gui.button(rail, "S", {
		Name = "SoloEmitters",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 8, 1, -78),
		Size = UDim2.fromOffset(28, 28),
		TextSize = 13,
	})
	app.soloIcon = Icons.mount(app.soloButton, "Solo", Gui.colors.muted, 16)
	app.soloIcon.Name, app.soloIcon.Visible, app.soloIcon.Position =
		"CompactIcon", false, UDim2.fromOffset(14, 13)

	app.soloCaption = Gui.label(app.soloButton, {
		Name = "CompactCaption",
		Text = "Solo",
		Position = UDim2.fromOffset(28, 0),
		Size = UDim2.new(1, -30, 1, 0),
		TextSize = 10,
		Visible = false,
	})

	Gui.label(rail, {
		Name = "SoloLabel",
		Text = "Solo",
		TextSize = 8,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.new(0, 2, 1, -76),
		Size = UDim2.fromOffset(40, 12),
	})

	Gui.label(rail, {
		Name = "NewLabel",
		Text = "New",
		TextSize = 8,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.new(0, 2, 1, -26),
		Size = UDim2.fromOffset(40, 12),
	})

	local function soloHint(): Help.Model
		return assert(Help.working("Solo", { mouse = preferences.mouse, keys = preferences.shortcuts }))
	end
	app.soloHint = soloHint

	app.soloButton:SetAttribute("HintOnly", true)
	app.soloButton:SetAttribute("PFXLongHintDelay", true)
	app.view.hint(app.soloButton, Help.plain(soloHint()))
	Help.apply(app.soloButton, soloHint())

	local function pressSolo(event: InputObject): boolean
		if not Input.isPress(event.UserInputType) or input:isBlocked(event, app.soloButton) then
			return false
		end

		local action = if input:matches("soloRestore", event, "click", app.soloButton)
			then "RestoreEmitters"
			elseif input:matches("soloLocal", event, "click", app.soloButton) then "SoloLocal"
			else nil
		if not action or not input:claimPress(event) then
			return false
		end

		input:blockPress(event)
		local ok = isolate(action)
		return ok
	end
	app.pressSolo = pressSolo

	scope:track(app.soloButton.InputBegan:Connect(pressSolo))
	scope:track(app.soloButton.Activated:Connect(function(event)
		if not input.active and not input:isBlocked(event, app.soloButton) then
			isolate("SoloGlobal")
		end
	end))
end

return SoloControls
