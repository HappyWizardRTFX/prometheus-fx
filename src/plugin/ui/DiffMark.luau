--!strict
local TextService = game:GetService("TextService")
local Gui = require(script.Parent.Gui)
local Theme = require(script.Parent.ThemeRegistry)
local Icons = require(script.Parent.Icons)
local PanelScale = require(script.Parent.PanelScale)

local DiffMark = {}

export type Kind = "text" | "caption" | "icon"

export type Options = {
	icon: GuiObject?,
	line: GuiObject?,
	hintOwner: GuiObject?,
	filled: boolean?,
}

type Text = TextLabel | TextButton | TextBox

type Entry = {
	mark: Frame,
	padding: UIPadding?,
	ownedPadding: boolean?,
	originalRight: UDim?,
	text: Text?,
	truncate: Enum.TextTruncate?,
	icon: GuiObject?,
	iconPosition: UDim2?,
	iconSize: UDim2?,
	appliedPosition: UDim2?,
	appliedSize: UDim2?,
	hintOwner: GuiObject,
	hint: string,
	link: RBXScriptConnection?,
	destroying: RBXScriptConnection?,
	options: Options,
}

local states = setmetatable({} :: { [GuiObject]: Entry }, { __mode = "k" })

local function textObject(object: GuiObject): Text?
	if object:IsA("TextButton") or object:IsA("TextLabel") or object:IsA("TextBox") then
		return object
	end

	return nil
end

local function removeHint(state: Entry)
	local current = state.hintOwner:GetAttribute("Hint")
	if type(current) == "string" and state.hint ~= "" and string.sub(current, -#state.hint) == state.hint then
		state.hintOwner:SetAttribute("Hint", string.sub(current, 1, #current - #state.hint))
	end

	state.hint = ""
end

local function restoreIcon(state: Entry)
	local icon = state.icon
	if icon then
		if icon.Position == state.appliedPosition and state.iconPosition then
			icon.Position = state.iconPosition
		end

		if icon.Size == state.appliedSize and state.iconSize then
			icon.Size = state.iconSize
		end
	end

	state.icon, state.iconPosition, state.iconSize = nil, nil, nil
	state.appliedPosition, state.appliedSize = nil, nil
end

local function restoreText(state: Entry)
	if state.padding then
		if state.ownedPadding then
			state.padding:Destroy()
		elseif state.originalRight then
			state.padding.PaddingRight = state.originalRight
		end
	end

	if state.text and state.truncate then
		local label = state.text :: any
		label.TextTruncate = state.truncate
	end

	state.padding, state.ownedPadding, state.originalRight, state.text, state.truncate =
		nil, nil, nil, nil, nil
end

local function clear(host: GuiObject)
	local state = states[host]
	if not state then
		return
	end

	states[host] = nil

	if state.link then
		state.link:Disconnect()
	end

	if state.destroying then
		state.destroying:Disconnect()
	end

	restoreText(state)
	restoreIcon(state)
	removeHint(state)
	state.mark:Destroy()
end

local function paint(state: Entry, host: GuiObject)
	local color = if state.options.filled then Gui.colors.text else Theme.highlight(host)
	local image = state.mark:FindFirstChild("Image")
	if image and image:IsA("ImageLabel") then
		Gui.paint(image, "ImageColor3", color)
	else
		Icons.color(state.mark, color)
	end

	state.mark.ZIndex = host.ZIndex + 1
end

local function layout(host: GuiObject, state: Entry, kind: Kind)
	if not host.Parent then
		return
	end

	local options, mark = state.options, state.mark
	local size = PanelScale.logicalSize(host)

	if kind == "icon" then
		local icon = options.icon
		if state.icon ~= icon then
			restoreIcon(state)
			state.icon = icon
		end

		if icon then
			if icon.Position ~= state.appliedPosition then
				state.iconPosition = icon.Position
			end

			if icon.Size ~= state.appliedSize then
				state.iconSize = icon.Size
			end

			local position = state.iconPosition or icon.Position
			local originalSize = state.iconSize or icon.Size

			if size.X < 27.5 then
				state.appliedSize = UDim2.fromOffset(14, 14)
				state.appliedPosition =
					UDim2.new(0, 1 + 14 * icon.AnchorPoint.X, 0.5, (icon.AnchorPoint.Y - 0.5) * 14)
			else
				state.appliedSize = if size.X <= 28.5 then UDim2.fromOffset(16, 16) else originalSize
				state.appliedPosition = position - UDim2.fromOffset(4, 0)
			end

			icon.Size = state.appliedSize :: UDim2
			icon.Position = state.appliedPosition :: UDim2
		end

		mark.Position = UDim2.fromOffset(math.max(0, size.X - (if size.X <= 28.5 then 10 else 11)), 1)
	else
		restoreIcon(state)
		local line = options.line or host
		local text = textObject(line)
		if text and (text :: Instance) ~= (state.text :: Instance?) then
			restoreText(state)
			local existing = text:FindFirstChildOfClass("UIPadding")
			local padding = if existing then existing :: UIPadding else Instance.new("UIPadding")
			state.padding, state.ownedPadding, state.originalRight =
				padding, existing == nil, padding.PaddingRight
			state.text, state.truncate = text, text.TextTruncate

			padding.PaddingRight = UDim.new(0, 13)

			if not existing then
				padding.Parent = text
			end

			local label = text :: any
			label.TextTruncate = Enum.TextTruncate.AtEnd
		end

		if text then
			local lineSize = PanelScale.logicalSize(text)
			local origin = PanelScale.logicalPosition(text, host)

			local measured =
				TextService:GetTextSize(text.Text, text.TextSize, text.Font, Vector2.new(10000, 100)).X

			local right = math.max(0, lineSize.X - 11)
			local measuredEnd = if kind == "caption"
					or text.TextXAlignment == Enum.TextXAlignment.Left
				then measured + 3
				else (lineSize.X - 13) / 2 + measured / 2 + 3

			mark.Position = UDim2.fromOffset(
				origin.X + math.clamp(measuredEnd, 0, right),
				origin.Y + (lineSize.Y - 10) / 2
			)
		end
	end

	paint(state, host)
end

function DiffMark.set(host: GuiObject, kind: Kind, marked: boolean, hint: string, options: Options?)
	if not marked then
		clear(host)
		return
	end

	local opts: Options = options or {}
	local state = states[host]
	if not state then
		local mark = Icons.mount(host, "NotEqual", Gui.colors.accent, 10)
		mark.Name = "DiffMark"
		mark.AnchorPoint = Vector2.zero
		mark.Interactable = false
		mark:SetAttribute("PFXPressPassThrough", true)
		mark:SetAttribute("PFXWheelPassThrough", true)

		local created: Entry = { mark = mark, options = opts, hintOwner = host, hint = "" }
		states[host] = created

		created.destroying = host.Destroying:Connect(function()
			local owned = states[host]
			if owned and owned.link then
				owned.link:Disconnect()
			end

			states[host] = nil
		end)

		created.link = host:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			local current = states[host]
			if current then
				layout(host, current, current.mark:GetAttribute("MarkKind") :: Kind)
			end
		end)
		state = created
	end

	if kind == "icon" then
		restoreText(state)
	end

	state.options = opts
	state.mark:SetAttribute("MarkKind", kind)
	removeHint(state)
	state.hintOwner = opts.hintOwner or host

	if hint ~= "" then
		local base = state.hintOwner:GetAttribute("Hint")
		state.hint = "\n" .. hint
		state.hintOwner:SetAttribute("Hint", (if type(base) == "string" then base else "") .. state.hint)
	end

	layout(host, state, kind)
end

return DiffMark
