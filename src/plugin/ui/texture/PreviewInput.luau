--!strict
-- Moving and zooming the picture with the mouse.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Input = require(script.Parent.Parent.InputAdapter)
local Context = require(script.Parent.Context)

local PreviewInput = {}

-- Connects the mouse and the zoom buttons.
function PreviewInput.create(editor: Context.Context)
	local scope = editor.scope
	local input = editor.input
	local hint = editor.hint
	local canvas = editor.canvas
	local ownsSource = editor.ownsSource
	local place = editor.place
	local setZoom = editor.setZoom

	scope:track(canvas:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		place(true)
		editor.syncDimensions()
	end))

	canvas:SetAttribute("PFXWheelOwner", "Texture")
	scope:track(canvas.InputChanged:Connect(function(event)
		if
			event.UserInputType == Enum.UserInputType.MouseWheel
			and not input.active
			and ownsSource()
			and not input:modalBlocked(canvas)
		then
			setZoom(editor.zoom * (if Input.wheelDelta(event) > 0 then 1.25 else 1 / 1.25))
		end
	end))

	local function beginPan(event: InputObject): boolean
		local projection = editor.project()
		if
			not input:matches("panTexture", event, "drag", canvas)
			or event.UserInputState ~= Enum.UserInputState.Begin
			or input.active
			or input:modalBlocked(canvas)
			or input.blockedButton == event.UserInputType
			or not ownsSource()
			or not projection.known
			or projection.limit == Vector2.zero
			or not input:claimPress(event)
		then
			return false
		end

		local before = editor.offset
		local captured = editor.textureKey
		input:begin(event, canvas, function(_, delta)
			if captured ~= editor.textureKey or not ownsSource() then
				input:finish(true)
				return
			end

			editor.offset = before + delta
			place()
		end, function(cancel)
			if cancel and captured == editor.textureKey then
				editor.offset = before
				place()
			end
		end, true)

		return true
	end
	editor.beginPan = beginPan

	scope:track(canvas.InputBegan:Connect(beginPan))

	for i, label in { "Fit", "-", "+" } do
		local button = editor.ghost(
			if i == 1 then "FitTexture" else if i == 2 then "ZoomOut" else "ZoomIn",
			label,
			Vector2.new(30, 22)
		)
		button.AnchorPoint, button.Position = Vector2.new(1, 1), UDim2.new(1, -6 - (3 - i) * 34, 1, -6)

		table.insert(editor.fitButtons, button)

		if hint then
			hint(button, if i == 1 then "Fit texture" else if i == 2 then "Zoom out" else "Zoom in")
		end

		local function zoomAction()
			if i == 1 then
				editor.fit()
			else
				setZoom(editor.zoom * (if i == 2 then 1 / 1.25 else 1.25))
			end
		end

		Registry.control(
			button,
			scope,
			"Texture." .. button.Name,
			if i == 1 then "Fit texture" elseif i == 2 then "Zoom out" else "Zoom in",
			"Texture",
			nil,
			zoomAction
		)

		scope:track(button.Activated:Connect(zoomAction))
	end
end

return PreviewInput
