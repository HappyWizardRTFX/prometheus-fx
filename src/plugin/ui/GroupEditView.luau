--!strict
local TextService = game:GetService("TextService")
local Gui = require(script.Parent.Gui)
local Theme = require(script.Parent.ThemeRegistry)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local DiffMark = require(script.Parent.DiffMark)
local Popover = require(script.Parent.GroupDiffPopover)
local PanelScale = require(script.Parent.PanelScale)

local View = { GROUP_BAR = 30 }

export type Mark = { kind: DiffMark.Kind, hint: string, options: DiffMark.Options? }

local function textWidth(label: TextLabel): number
	return TextService:GetTextSize(label.Text, label.TextSize, label.Font, Vector2.new(10000, 100)).X
end

local function caption(parent: GuiObject, name: string, size: number, x: number): TextLabel
	local label = Gui.label(parent, {
		Name = name,
		Position = UDim2.fromOffset(x, 0),
		Size = UDim2.new(1, -x, 1, 0),
		TextSize = size,
		Interactable = false,
		ZIndex = parent.ZIndex + 1,
	})
	label:SetAttribute("PFXPressPassThrough", true)
	label:SetAttribute("PFXWheelPassThrough", true)

	return label
end

local function paintIcon(icon: Frame, key: "accent" | "text" | "muted")
	local image = icon:FindFirstChild("Image")
	if image and image:IsA("ImageLabel") then
		Gui.paint(image, "ImageColor3", if key == "accent" then Theme.highlight(icon) else Gui.colors[key])
	else
		Icons.color(icon, Gui.colors[key])
	end
end

local function parentCaption(context: Popover.Context, target: Instance): string
	local parent = target.Parent
	if not parent then
		return ""
	end

	local matches = false

	for _, member in context.roster.eligible do
		if member.emitter ~= target and member.emitter.Name == target.Name then
			matches = true

			if member.parent and member.parent.Name == parent.Name and parent.Parent then
				return " · " .. parent.Parent.Name .. "." .. parent.Name
			end
		end
	end

	return if matches then " · " .. parent.Name else ""
end

function View.new(
	host: GuiObject,
	scope: Scope.Scope,
	hint: (GuiObject, string, Scope.Scope?) -> (),
	back: () -> (),
	actions: Popover.Actions
)
	local root = Gui.frame(host, {
		Name = "GroupBar",
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 8,
	})
	scope:own(root)

	local divider = Gui.frame(root, {
		Name = "Divider",
		Position = UDim2.fromOffset(8, 29),
		Size = UDim2.new(1, -16, 0, 1),
		BackgroundColor3 = Gui.tint("divider", Gui.colors.border),
		ZIndex = 9,
	})
	divider.Interactable = false

	local backButton = Gui.button(root, "", {
		Name = "GroupBack",
		Position = UDim2.fromOffset(8, 3),
		ZIndex = 9,
	})
	local chevron = Icons.mount(backButton, "ChevronLeft", Gui.colors.text, 12)
	chevron.AnchorPoint = Vector2.zero
	chevron.Position = UDim2.fromOffset(6, 6)

	paintIcon(chevron, "text")
	local backText = caption(backButton, "Caption", 12, 20)
	hint(backButton, "Back to Selection", scope)

	local registry = Registry.of(backButton)
	if registry then
		registry:exclude(backButton, "Back to Selection", "Helper")
	end

	scope:track(backButton.Activated:Connect(back))

	local star = Icons.mount(root, "PrimaryStar", Gui.colors.accent, 14)
	star.Name = "GroupStar"
	star.AnchorPoint = Vector2.zero
	paintIcon(star, "accent")

	local name = caption(root, "GroupName", 12, 0)
	name.Interactable = true
	hint(name, "", scope)

	local suffix = caption(root, "GroupParent", 12, 0)
	Gui.paint(suffix, "TextColor3", Gui.colors.muted)

	local chip = Gui.button(root, "", {
		Name = "GroupDiff",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 4),
		BackgroundTransparency = 1,
		BackgroundColor3 = Gui.tint("selection", Gui.colors.groupHover),
		ZIndex = 9,
	})
	local corner = chip:FindFirstChildOfClass("UICorner")

	if corner then
		corner.CornerRadius = UDim.new(0, 11)
	end

	Gui.stroke(chip, Gui.tint("accent", Gui.colors.accent))
	local sign = Icons.mount(chip, "NotEqual", Gui.colors.accent, 12)
	sign.AnchorPoint = Vector2.zero
	sign.Position = UDim2.fromOffset(7, 4)
	paintIcon(sign, "accent")

	local chipText = caption(chip, "Caption", 11, 23)
	Gui.paint(chipText, "TextColor3", Theme.highlight(chip))
	hint(chip, "", scope)

	if registry then
		registry:exclude(chip, "Group differences", "Helper")
	end

	scope:track(chip.MouseEnter:Connect(function()
		chip.BackgroundTransparency = 0
	end))

	scope:track(chip.MouseLeave:Connect(function()
		chip.BackgroundTransparency = 1
	end))

	local status = caption(root, "GroupStatus", 11, 0)
	status.TextXAlignment = Enum.TextXAlignment.Right
	Gui.paint(status, "TextColor3", Gui.colors.muted)

	local popup = Popover.new(host, chip, scope, actions)
	scope:track(chip.Activated:Connect(function()
		popup.toggle()
	end))

	local activeMarks: { [GuiObject]: Mark } = {}
	local function marks(nextMarks: { [GuiObject]: Mark })
		for control, old in activeMarks do
			if not nextMarks[control] then
				DiffMark.set(control, old.kind, false, "")
			end
		end

		for control, mark in nextMarks do
			DiffMark.set(control, mark.kind, true, mark.hint, mark.options)
		end

		activeMarks = nextMarks
	end

	local function hide()
		root.Visible = false
		chip.BackgroundTransparency = 1
		marks({})
		popup.close()
	end

	scope:addCleanup(hide)

	local context: Popover.Context? = nil
	local left = 0
	local function layout()
		local current = context
		if not current or not root.Visible then
			return
		end

		paintIcon(star, "accent")
		paintIcon(sign, "accent")
		Gui.paint(chipText, "TextColor3", Theme.highlight(chip))

		local width = math.max(0, PanelScale.logicalSize(host).X - left)
		local short = width < 300
		local roster = current.roster
		local target = roster.primary
		local report = current.reports[current.module]

		backText.Text = if short then tostring(roster.size) else ("%d emitters"):format(roster.size)
		local backWidth =
			math.max(if short then 34 else 0, 20 + textWidth(backText) + (if short then 7 else 9))
		backButton.Size = UDim2.fromOffset(backWidth, 24)
		chip.Visible = report.count > 0
		if not chip.Visible then
			chip.BackgroundTransparency = 1
		end

		chipText.Text = if short
			then tostring(report.count)
			else (if report.count == 1 then "%d differs" else "%d differ"):format(report.count)

		local chipWidth =
			math.max(if short then 30 else 0, 24 + textWidth(chipText) + (if short then 8 else 9))
		chip.Size = UDim2.fromOffset(chipWidth, 22)
		chip:SetAttribute("DifferenceCount", report.count)

		chip:SetAttribute(
			"Hint",
			(if report.count == 1 then "%d setting differs" else "%d settings differ"):format(report.count)
				.. " between the selected emitters. Click to list "
				.. (if report.count == 1 then "it." else "them.")
		)

		status.Text = if target then "All match" else "All read only"
		status.Visible = not (short or chip.Visible)
		local right = width
			- 8
			- (if chip.Visible then chipWidth else if status.Visible then textWidth(status) else 0)

		status.Position, status.Size =
			UDim2.fromOffset(math.max(8, right), 0), UDim2.fromOffset(textWidth(status), 30)

		local starX = 8 + backWidth + 8
		local contentRight = right - (if chip.Visible or status.Visible then 8 else 0)
		star.Visible = target ~= nil and contentRight - starX >= 14
		star.Position = UDim2.fromOffset(starX, 8)
		local nameX = starX + (if star.Visible then 18 else 0)
		local nameRoom = math.max(0, contentRight - nameX)

		name.Text = if target then target.Name else "Read only"
		name:SetAttribute("Hint", if target then target:GetFullName() else "")
		Gui.paint(name, "TextColor3", if target then Gui.colors.text else Gui.colors.muted)
		name.Visible = nameRoom >= 24
		suffix.Text = if target then parentCaption(current, target) else ""

		local measured = textWidth(name)
		suffix.Visible = name.Visible and suffix.Text ~= "" and measured + textWidth(suffix) <= nameRoom
		name.Position = UDim2.fromOffset(nameX, 0)
		name.Size = UDim2.fromOffset(math.min(measured + 1, nameRoom), 30)

		suffix.Position, suffix.Size =
			UDim2.fromOffset(nameX + measured, 0), UDim2.fromOffset(textWidth(suffix), 30)
	end

	scope:track(host:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))

	return {
		root = root,
		back = backButton,
		backToSelection = back,
		chip = chip,
		popup = popup,
		marks = marks,
		hide = hide,

		render = function(nextContext: Popover.Context, railWidth: number, top: number)
			context, left = nextContext, railWidth
			root.Position, root.Size =
				UDim2.fromOffset(railWidth, top), UDim2.new(1, -railWidth, 0, View.GROUP_BAR)
			root.Visible = true
			layout()
			popup.update(nextContext)
		end,
	}
end

View.reveal = Popover.reveal
return View
