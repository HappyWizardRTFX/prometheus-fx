--!strict
local MouseGestures = require(script.Parent.Parent.editor.MouseGestures)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Sizes = require(script.Parent.Parent.editor.PopupSizes)
local Preferences = require(script.Parent.Parent.editor.Preferences)
local Scale = require(script.Parent.PopupScale)
local PanelScale = require(script.Parent.PanelScale)
local Tokens = require(script.Parent.DesignTokens)
local TextService = game:GetService("TextService")

local Controls = {}
function Controls.new(
	frame: Frame,
	scope: Scope.Scope,
	input: Input.Input?,
	prefs: Preferences.Settings,
	owner: Instance,
	save: () -> (),
	hint: (GuiObject, string) -> (),
	relayout: () -> (),
	headerMove: GuiObject?
)
	local function button(name: string, x: number): TextButton
		return Gui.button(frame, "", {
			Name = name,
			Position = UDim2.new(1, x, 0, 7),
			Size = UDim2.fromOffset(26, 26),
			BackgroundTransparency = 1,
			ZIndex = 97,
		})
	end

	local bigger, smaller = button("Bigger", -116), button("Smaller", -86)

	-- Concept 1: the Search loupe sits left of the size controls with a thin divider.
	local search = button("Search", -151)
	search.BackgroundTransparency = 0.28
	Gui.paint(search, "BackgroundColor3", Gui.tint("buttonFill", Gui.colors.button))
	Gui.stroke(search, Gui.tint("chipStroke", Tokens.colors.chipStroke))
	search:SetAttribute("PFXCompactHint", true)

	local divider = Gui.frame(frame, {
		Name = "SearchDivider",
		Position = UDim2.new(1, -121, 0, 13),
		Size = UDim2.fromOffset(1, 14),
		BackgroundColor3 = Gui.tint("divider", Tokens.colors.divider),
		Interactable = false,
		ZIndex = 97,
	})

	local searching = false
	local toast = Gui.frame(frame, {
		Name = "SizeNotice",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -155, 0, 6),
		Size = UDim2.fromOffset(166, 28),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Interactable = false,
		Visible = false,
		ZIndex = 106,
	})
	Gui.corner(toast, 5)

	local check = Icons.mount(toast, "Check", Gui.colors.accent, 14)
	check.Position = UDim2.new(0, 14, 0.5, 0)

	local caption = Gui.label(toast, {
		Name = "Caption",
		Size = UDim2.fromScale(1, 1),
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 12,
		ZIndex = 108,
	})

	local hide: thread? = nil
	local noticeReset = false

	local function showNotice(visible: boolean)
		if headerMove then
			headerMove.Size = if searching
				then UDim2.fromOffset(23, 30)
				else UDim2.new(1, -158 - (if visible then toast.Size.X.Offset + 4 else 0), 0, 30)
		end

		toast.Visible = visible and not searching
	end

	local function setSearching(on: boolean)
		searching = on

		for _, object: GuiObject in { bigger :: GuiObject, smaller, search, divider } do
			object.Visible = not on
		end

		showNotice(false)
	end

	local function updateCaption()
		local requested = Sizes.normalize(prefs.settingsScale)
		local actual = math.round(PanelScale.scaleOf(frame) * 100)
		local clamped = actual ~= requested
		caption.Text = if clamped
			then requested .. " → " .. actual .. " %"
			else if noticeReset then "Size reset to " .. requested .. "%" else tostring(requested) .. "%"

		local inset = if noticeReset then 18 else 0
		local textWidth =
			TextService:GetTextSize(caption.Text, caption.TextSize, caption.Font, Vector2.new(1000, 28)).X

		toast.Size =
			UDim2.fromOffset(math.max(if noticeReset then 164 else 58, math.ceil(textWidth) + inset + 20), 28)

		caption.Position = UDim2.fromOffset(inset, 0)
		caption.Size = UDim2.new(1, if noticeReset then -20 else 0, 1, 0)
		check.Visible = noticeReset
	end

	local icons = {
		[bigger] = Icons.mount(bigger, "TextBigger", Gui.colors.text, 16),
		[smaller] = Icons.mount(smaller, "TextSmaller", Gui.colors.text, 16),
	}

	local searchIcon = Icons.mount(search, "Search", Gui.colors.text, 15)

	local function control(held: boolean)
		for _, child in frame:GetChildren() do
			if child:IsA("ScrollingFrame") then
				child.ScrollingEnabled = not held
			end
		end
	end

	local function sync()
		if scope.destroyed or not frame.Parent then
			return
		end

		local percent = Sizes.normalize(prefs.settingsScale)
		local applied = PanelScale.scaleOf(frame)
		local nextPixels = if applied > 1.15 then 24 else 16

		-- Icons retains each frame and changes its approved raster as Size changes.
		for target, icon in icons do
			local logicalPixels = math.round(nextPixels / applied)
			icon.Size = UDim2.fromOffset(logicalPixels, logicalPixels)

			target:SetAttribute(
				"Hint",
				(if target == bigger then "Bigger" else "Smaller")
					.. " · now "
					.. percent
					.. "% · Right-click: reset"
			)
		end

		local searchPixels = math.round((if applied > 1.15 then 30 else 15) / applied)
		searchIcon.Size = UDim2.fromOffset(searchPixels, searchPixels)
		local checkPixels = math.round(14 / applied)
		check.Size = UDim2.fromOffset(checkPixels, checkPixels)

		if toast.Visible then
			updateCaption()
			showNotice(true)
		end
	end

	local transform = frame:FindFirstChildOfClass("UIScale")
	if transform then
		-- Deferred owner attributes can reach the popup after change() first runs.
		-- Size the icon again from the scale that was actually applied.
		scope:track(transform:GetPropertyChangedSignal("Scale"):Connect(sync))
	end

	hint(bigger, "Bigger")
	hint(smaller, "Smaller")

	local function change(direction: number, reset: boolean?): boolean
		if not frame.Visible or (input and input:modalBlocked(frame)) then
			return false
		end

		local nextPercent = if reset
			then Sizes.settingsDefault
			else Sizes.step(prefs.settingsScale, direction)
		if nextPercent ~= prefs.settingsScale then
			prefs.settingsScale = nextPercent
			owner:SetAttribute(Scale.attribute, nextPercent)
			save()
		end

		sync()
		relayout()
		noticeReset = reset == true
		updateCaption()
		showNotice(true)

		if hide then
			task.cancel(hide)
		end

		hide = task.delay(1, function()
			hide = nil
			showNotice(false)
		end)

		return true
	end

	local seen: { [InputObject]: boolean } = setmetatable({}, { __mode = "k" }) :: any
	local function route(event: InputObject, surface: GuiObject?): boolean
		if
			not frame.Visible
			or not input
			or (
				event.UserInputType ~= Enum.UserInputType.MouseWheel
				and event.UserInputType ~= Enum.UserInputType.MouseButton2
			)
		then
			return false
		end

		if seen[event] then
			return true
		end

		if surface and surface ~= frame and not surface:IsDescendantOf(frame) and not input:inside(frame) then
			return false
		end

		if not surface and not input:inside(frame) then
			return false
		end

		input:captureModifiers(event)
		local ctrl = MouseGestures.held("scale", input.mouseSettings, input.modifiers)
		control(ctrl == true)

		if not ctrl then
			return false
		end

		seen[event] = true
		task.defer(function()
			seen[event] = nil
		end)

		if event.UserInputType == Enum.UserInputType.MouseButton2 then
			input:blockPress(event)
			return change(0, true)
		end

		local sign = math.sign(Input.wheelDelta(event))
		if sign == 0 then
			return true
		end

		return change(sign)
	end

	for target, direction in { [bigger] = 1, [smaller] = -1 } do
		local function adjust(): boolean
			return change(direction)
		end

		Registry.control(
			target,
			scope,
			"Settings.Size." .. target.Name,
			"Settings · " .. target.Name,
			"Settings",
			if direction > 0 then "TextBigger" else "TextSmaller",
			adjust
		)

		scope:track(target.Activated:Connect(adjust))
		scope:track(target.MouseButton2Click:Connect(function()
			if not input or not input.blockedButton then
				change(0, true)
			end
		end))
	end

	scope:track(frame:GetPropertyChangedSignal("Visible"):Connect(function()
		if not frame.Visible then
			showNotice(false)
			control(false)
		end
	end))

	scope:addCleanup(function()
		if hide then
			task.cancel(hide)
		end
	end)

	sync()

	return {
		bigger = bigger,
		smaller = smaller,
		search = search,
		searchDivider = divider,
		setSearching = setSearching,
		toast = toast,
		check = check,
		change = change,
		route = route,
		control = control,
		sync = sync,
	}
end

return Controls
