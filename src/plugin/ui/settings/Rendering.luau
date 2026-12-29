--!strict
-- Shows the current preferences in the window.
local Gui = require(script.Parent.Parent.Gui)
local Help = require(script.Parent.Parent.HelpContent)
local Icons = require(script.Parent.Parent.Icons)
local Names = require(script.Parent.Parent.Parent.editor.ShortcutNames)
local NumberFormat = require(script.Parent.Parent.Parent.editor.NumberFormat)
local PopupScale = require(script.Parent.Parent.PopupScale)
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Context = require(script.Parent.Context)

local Rendering = {}

-- The state of every switch by the name of its action.
local function toggleState(window: Context.Context): { [string]: boolean }
	local prefs, input = window.prefs, window.input

	return {
		LogWheelEvents = input ~= nil and input.wheelDiagnostics ~= nil and input.wheelDiagnostics.enabled(),
		ShowTooltips = prefs.showTooltips,
		SnapGlow = prefs.snapHeldGlow,
		RefitOnRelease = prefs.refitOnRelease,
		DragValues = prefs.dragValues,
		Crossing = prefs.crossing,
		KeepRange = prefs.keepInRange,
		ModeFeedback = prefs.modeFeedback,
		Bump = prefs.bumpAtLimits,
		ShapeBar = prefs.keyShapeBar,
		LifeStrip = prefs.lifeStrip,
		LifeStripTexture = prefs.lifeStripTexture,
		TextureCopyLabel = prefs.textureCopyLabel,
		FlipbookSync = prefs.flipbookSync,
		ShowTimeline = prefs.emitterTimeline,
		EffectTimer = prefs.effectTimer,
		MutedInExplorer = prefs.showMutedInExplorer,
	}
end

local function renderFitHint(window: Context.Context)
	local accuracy = window.accuracy
	local counts = if accuracy and accuracy.counts then accuracy.counts() else nil

	if counts and counts.Loose and counts.Normal and counts.Precise then
		window.fitHint.Text = string.format(
			"Loose: %d pts · Normal: %d pts · Precise: %d pts",
			counts.Loose,
			counts.Normal,
			counts.Precise
		)
	else
		window.fitHint.Text = "Fewer points: lighter. More points: closer to your curve."
	end
end

local function renderNewKeys(window: Context.Context)
	local withTangents = window.prefs.newKeyTangents
	window.keyShapes.render(window.prefs.newKeyShape)
	window.keyTangents.render(if withTangents then "Tangents" else "")

	window.keyCheck.Visible = withTangents
	Icons.color(window.keyCheck, Gui.colors.accent)
	window.keyCaptions[3].Size = UDim2.new(1, if withTangents then -43 else -27, 1, 0)

	for index, button in window.keyChoices do
		window.keyCaptions[index].TextColor3 = button.TextColor3
		Icons.color(window.keyGlyphs[index], button.TextColor3)
	end
end

local function renderNewEffectTextures(window: Context.Context)
	for address, button in window.textureButtons do
		local selected = address == window.prefs.newEffectTexture

		Gui.paint(
			button,
			"BackgroundColor3",
			if selected
				then Gui.tint("selection", Tokens.colors.selFill)
				else Gui.tint("insetField", Tokens.colors.insetField)
		)

		window.textureStrokes[address].Enabled = selected
	end
end

local function renderSelectionPolicy(window: Context.Context)
	local prefs = window.prefs

	window.policyChoices.render(
		if prefs.otherSelection == "Hide"
			then "Hide"
			elseif prefs.emptySelection == "Hide" then "HideEmpty"
			else "Keep"
	)
end

local function renderTabs(window: Context.Context)
	for name, button in window.tabButtons do
		local page = if name == "Editor" then window.context().page else name

		Gui.paint(
			button,
			"BackgroundColor3",
			if window.page == page and not window.searching()
				then Gui.tint("selection", Tokens.colors.selFill)
				else Gui.tint("background", Gui.colors.background)
		)
	end
end

local function renderToleranceField(window: Context.Context, custom: boolean)
	local tolerance, help, draft = window.tolerance, window.numericHelp, window.toleranceDraft
	tolerance.Visible = custom
	window.reset.Visible = custom
	window.toleranceLabel.Text = "Fit accuracy"

	if help.Text == "" then
		help.Text = window.dragHelp()
	end

	help.Visible = custom

	-- Never replace a number while it is being typed.
	local typing = tolerance:IsFocused() or (draft and (draft.editing() or draft.retain()))
	if not typing then
		tolerance.Text = Gui.number(window.prefs.tolerance)
	end
end

local function accuracyText(window: Context.Context): string
	local artifact = if window.accuracy then window.accuracy.artifact() else nil
	if not artifact then
		return "Waiting for a verified fit."
	end

	if artifact.status == "Rejected" or artifact.status == "Unsupported" then
		return "No native fit: " .. (artifact.diagnostics[1] or artifact.status)
	end

	local count = if artifact.points
		then #artifact.points
		elseif artifact.colorPoints then #artifact.colorPoints
		else 0

	return string.format(
		"Fit: %d of 20 points; error %s / %s",
		count,
		NumberFormat.edit(artifact.error),
		NumberFormat.edit(artifact.tolerance)
	)
end

-- Returns whether the shortcut differs from its default.
local function renderShortcut(window: Context.Context, name: string, button: TextButton): boolean
	local prefs = window.prefs
	local chord = prefs.shortcuts[name] or ""
	local changed = chord ~= (Preferences.defaults[name] or "")
	local editing = name == window.editAction
	local reset, remove = window.resetKeys[name], window.removeKeys[name]

	Gui.paint(
		button,
		"BackgroundColor3",
		if editing
			then Gui.tint("selection", Tokens.colors.selFill)
			else Gui.tint("buttonFill", Gui.colors.button)
	)

	reset.Visible = changed
	reset.Active = changed and not window.keySaving
	reset.Interactable = reset.Active

	remove.Active = not window.keySaving and chord ~= ""
	remove.Interactable = remove.Active
	Icons.color(window.removeIcons[name], if remove.Active then Gui.colors.text else Gui.colors.dim)

	button.Active = not window.keySaving
	window.bindingValues[name].Text = if editing
		then "Press a key · Esc cancels"
		elseif chord == "" then "—"
		else Names.display(chord)

	local model = Help.card("Keys", name, prefs.mouse, prefs.shortcuts)
	if model then
		Help.apply(button, model)
		Help.apply(window.keyRows[name], model)
	end

	return changed
end

local function renderShortcuts(window: Context.Context)
	window.showTricks(window.frame.Visible and window.page == "Keys")

	local anyChanged = false
	for name, button in window.bindings do
		if renderShortcut(window, name, button) then
			anyChanged = true
		end
	end

	local resetAll = window.resetAll
	resetAll.Active = anyChanged and not window.keySaving
	resetAll.Interactable = resetAll.Active
	resetAll.TextTransparency = if resetAll.Active then 0 else 0.45
end

local function render(window: Context.Context)
	local prefs = window.prefs
	window.frame:SetAttribute(PopupScale.attribute, prefs.settingsScale)
	window.sizing.check()
	window.runtimeCardLayout()
	window.newButton.render(prefs.newLeftMenu, prefs.newRightMenu)
	window.keyConflictCounter.Text = tostring(Names.conflictCount(prefs.shortcuts)) .. " conflicts"
	window.cancelLayout()

	if window.page == "Mouse" then
		window.mouseView.render()
	end

	-- The text decides how tall its card is, so it comes before the layout.
	local mode = if window.accuracy then window.accuracy.mode() else "Custom"
	renderFitHint(window)
	window.layout()
	window.layoutPictures.show(window.frame.Visible and window.page == "Emitter", prefs.emitterLayout)

	window.modes.render(mode)
	window.edgeChoices.render(prefs.edgeBehavior)
	window.renderGrow()
	window.heights.render(tostring(Preferences.inspectorSize(prefs.inspectorHeight)))
	renderNewKeys(window)
	renderNewEffectTextures(window)

	window.appearance.render(prefs.themeMode)
	renderSelectionPolicy(window)
	renderTabs(window)
	window.envelopeChoices.render(prefs.envelopeFill)
	window.gridChoices.render(prefs.gridStyle)

	for name, value in toggleState(window) do
		window.toggles[name].render(value)
	end

	renderToleranceField(window, mode == "Custom")
	window.accuracyStats.Text = accuracyText(window)
	renderShortcuts(window)
	window.examples.refresh()

	if window.searchView then
		window.searchView.render()
	end
end

function Rendering.create(window: Context.Context)
	window.toggleState = function()
		return toggleState(window)
	end

	window.render = function()
		render(window)
	end
end

return Rendering
