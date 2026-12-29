--!strict
local Gui = {}

local NumberFormat = require(script.Parent.Parent.editor.NumberFormat)
local Theme = require(script.Parent.ThemeRegistry)
local ButtonFeedback = require(script.Parent.ButtonFeedback)
local WidgetCursor = require(script.Parent.WidgetCursor)

Gui.tint = Theme.ref
Gui.paint = Theme.paint
Gui.invalidate = Theme.invalidate
Gui.textMinimum = Theme.textMinimum

function Gui.groupOpacity(group: CanvasGroup, value: number)
	if group.GroupTransparency ~= value then
		group.GroupTransparency = value
		Theme.invalidate(group)
	end
end

Gui.colors = require(script.Parent.ThemeTokens).dark

-- Dynamic property assignment stays at this GUI construction boundary.
local function configure(instance: Instance, props: { [string]: any }, parent: Instance?)
	local refs: { [string]: Theme.ColorRef } = {}
	local target: any = instance

	for key, value in props do
		if key == "TextMinimum" or key == "Feedback" then
			continue
		elseif type(value) == "table" and value.themeToken ~= nil then
			refs[key] = value
			target[key] = value.base
		else
			target[key] = value
		end
	end

	if instance:IsA("TextLabel") or instance:IsA("TextBox") or instance:IsA("TextButton") then
		local floor = if instance:IsA("TextButton") then 12 else 10
		target.TextSize = math.max(floor, target.TextSize)
	end

	-- Widget hosts may supply a transient container (e.g. embedded panels).
	instance.Parent = if type(parent) == "table" then (parent :: any).container else parent

	if props.TextMinimum then
		Theme.textMinimum(instance, props.TextMinimum)
	end

	for key, ref in refs do
		Theme.paint(instance, key, ref)
	end
end

function Gui.frame(parent: Instance?, props: { [string]: any }): Frame
	local frame = Instance.new("Frame")
	frame.BorderSizePixel = 0
	configure(frame, props, parent)

	return frame
end

function Gui.label(parent: Instance, props: { [string]: any }): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Font = Enum.Font.Gotham
	label.TextSize = 12
	label.TextColor3 = Gui.colors.text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextTruncate = Enum.TextTruncate.AtEnd

	configure(label, props, parent)
	return label
end

function Gui.button(parent: Instance, text: string, props: { [string]: any }?): TextButton
	local button = Instance.new("TextButton")
	button.BorderSizePixel = 0
	button.BackgroundColor3 = Gui.colors.button
	button.Font = Enum.Font.GothamMedium
	button.TextSize = 12
	button.TextColor3 = Gui.colors.text
	button.AutoButtonColor = false
	button.TextTruncate = Enum.TextTruncate.AtEnd
	button.Text = text

	configure(button, props or {}, parent)

	if not props or props.BackgroundColor3 == nil then
		Theme.paint(button, "BackgroundColor3", Theme.ref("buttonFill", Gui.colors.button))
	end

	Gui.corner(button, 6)

	if
		(not props or (props.AutoButtonColor ~= false and props.Feedback ~= false))
		and button.BackgroundTransparency < 1
	then
		ButtonFeedback.attach(button)
	end

	return button
end

function Gui.corner(parent: Instance, radius: number)
	local corner = parent:FindFirstChildOfClass("UICorner") or Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

function Gui.textbox(parent: Instance, props: { [string]: any }): TextBox
	local box = Instance.new("TextBox")
	box.TextTruncate = Enum.TextTruncate.AtEnd
	box.Text = ""
	box.ClearTextOnFocus = false
	box.TextSize = 14
	box.Font = Enum.Font.GothamMedium
	box.TextColor3 = Gui.colors.text
	box.BackgroundColor3 = Gui.colors.canvas
	box.BorderSizePixel = 0

	configure(box, props, parent)

	if props.BackgroundColor3 == nil then
		Theme.paint(box, "BackgroundColor3", Theme.ref("insetField", Gui.colors.canvas))
	end

	Gui.corner(box, 5)
	WidgetCursor.watchText(box)
	return box
end

function Gui.scroller(parent: Instance, props: { [string]: any }): ScrollingFrame
	local frame = Instance.new("ScrollingFrame")
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.ScrollBarThickness = 4
	configure(frame, props, parent)

	return frame
end

function Gui.stroke(parent: Instance, color: Color3 | Theme.ColorRef, thickness: number?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border

	if parent:IsA("GuiButton") or parent:IsA("TextBox") then
		stroke.BorderStrokePosition = Enum.BorderStrokePosition.Inner
	end

	stroke.Color = if typeof(color) == "Color3" then color :: Color3 else (color :: Theme.ColorRef).base
	stroke.Thickness = thickness or 1
	stroke.Parent = parent
	Theme.paint(stroke, "Color", color)

	return stroke
end

function Gui.number(n: number): string
	return NumberFormat.display(n)
end

return Gui
