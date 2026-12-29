--!strict
local RunService = game:GetService("RunService")
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Platform = require(script.Parent.Parent.studio.TexturePlatform)
local TextureId = require(script.Parent.Parent.studio.TextureId)
local DragData = require(script.Parent.Parent.studio.TextureDragData)
local rejected = require(script.Parent.ThemeTokens).actionNotice.hideStroke

local Drop = {}
function Drop.new(
	root: GuiObject,
	scope: Scope.Scope,
	input: Input.Input,
	apply: (TextureId.TextureRef) -> boolean,
	validTarget: (() -> boolean)?
)
	local pending = Gui.tint("divider", Gui.colors.border)
	local accepted = Gui.tint("accent", Gui.colors.accent)

	local overlay = Gui.frame(root, {
		Name = "TextureDrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = pending,
		BackgroundTransparency = 0.85,
		Visible = false,
		Interactable = false,
		ZIndex = 61,
	})
	local stroke = Gui.stroke(overlay, pending, 2)

	local label = Gui.label(overlay, {
		Name = "DropStatus",
		Size = UDim2.new(1, -12, 0, 26),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 62,
	})

	local hovered: TextureId.TextureRef? = nil
	local generation = 0
	local function leave()
		generation += 1
		hovered = nil
		overlay.Visible = false
	end

	local function ready(): boolean
		return root.Visible
			and not RunService:IsRunning()
			and (not validTarget or validTarget())
			and input.widget.Enabled
			and not scope.destroyed
			and not input.active
			and not input:modalBlocked(root)
	end

	local function enter(payload: any)
		local id = DragData.image(payload)
		if not ready() or not id then
			leave()
			return
		end

		if hovered == id then
			return
		end

		generation += 1
		local token = generation
		hovered = id
		label.Text = "Checking image..."
		Gui.paint(overlay, "BackgroundColor3", pending)
		Gui.paint(stroke, "Color", pending)

		overlay.Visible = true
		task.defer(function()
			local kind = if type(id) == "number" then Platform.classify(id) else nil
			local isImage = if type(id) == "number"
				then kind == Enum.AssetType.Image.Value
				else Platform.resolveImage(id) ~= nil

			if token ~= generation or not ready() then
				return
			end

			label.Text = if isImage
				then "Drop to use on emitter"
				elseif kind == Enum.AssetType.Decal.Value then "Decal ID — use Copy Texture ID"
				elseif kind then "Not an image — " .. Platform.assetTypeName(kind)
				else "Could not verify this image"

			local color = if isImage then accepted else rejected
			Gui.paint(overlay, "BackgroundColor3", color)
			Gui.paint(stroke, "Color", color)
		end)
	end

	local function drop(payload: any): boolean
		local id = DragData.image(payload)
		leave()
		return id ~= nil and ready() and apply(id)
	end

	if input.widget.PluginDragEntered then
		local widget = input.widget
		scope:track(widget.PluginDragEntered:Connect(enter))
		scope:track(widget.PluginDragMoved:Connect(enter))
		scope:track(widget.PluginDragLeft:Connect(leave))
		scope:track(widget.PluginDragDropped:Connect(drop))
	end

	scope:track(input.widget.WindowFocusReleased:Connect(leave))
	scope:track(root:GetPropertyChangedSignal("Visible"):Connect(function()
		if not root.Visible then
			leave()
		end
	end))

	return { enter = enter, leave = leave, drop = drop, overlay = overlay, label = label }
end

return Drop
