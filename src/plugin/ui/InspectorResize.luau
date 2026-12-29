--!strict
local Gui = require(script.Parent.Gui)
local Input = require(script.Parent.InputAdapter)
local PanelScale = require(script.Parent.PanelScale)
local Scope = require(script.Parent.Scope)

local Resize = {}

function Resize.bind(
	root: Frame,
	fields: GuiObject,
	input: Input.Input,
	scope: Scope.Scope,
	save: (number) -> boolean
)
	local line = Gui.frame(fields, {
		Name = "InspectorResizeLine",
		Position = UDim2.fromOffset(0, -1),
		Size = UDim2.new(1, 0, 0, 2),
		BackgroundColor3 = Gui.tint("selectedStroke", Gui.colors.accent),
		Interactable = false,
		Visible = false,
		ZIndex = 8,
	})

	local cursor = if input.cursor then input.cursor.fork("rbxasset://SystemCursors/SizeNS") else nil
	local dragging = false

	local function show(visible: boolean)
		if line.Visible ~= visible then
			line.Visible = visible

			if cursor then
				if visible then
					cursor.start()
				else
					cursor.stop()
				end
			end
		end
	end

	local function hover(control: boolean): boolean
		local enabled = root.Visible
			and fields.Visible
			and input.widget.Enabled
			and root:GetAttribute("PFXSmallLayout") ~= true
			and not input:modalBlocked(fields)

		local p = input:position(fields)
		local hit = enabled
			and control
			and math.abs(p.Y) <= 4
			and p.X >= 0
			and p.X <= PanelScale.logicalSize(fields).X

		if dragging and (not control or not enabled) then
			input:finish(not enabled)
		end

		show(hit or dragging)
		return hit
	end

	local function press(event: InputObject): boolean
		-- The priority router is already dispatching this press.
		if
			not Input.isButton(event, "Left")
			or input.active
			or not hover(input:snapshot(event, "click").ctrl)
			or input:isBlocked(event, fields, true)
			or not input:claimPress(event)
		then
			return false
		end

		input:blockPress(event)
		local before = (root:GetAttribute("InspectorHeight") :: number?) or 108
		local chosen = before

		dragging = true
		input:begin(event, root, function(_, delta)
			local height = math.clamp(math.round(before - delta.Y), 72, 144)
			if height ~= chosen then
				chosen = height
				root:SetAttribute("InspectorHeight", chosen)
			end
		end, function(cancel)
			dragging = false
			show(false)

			if cancel or (chosen ~= before and not save(chosen)) then
				root:SetAttribute("InspectorHeight", before)
			end
		end, true, nil, nil, root)

		return true
	end

	scope:track(input.widget.WindowFocusReleased:Connect(function()
		show(false)
	end))

	scope:addCleanup(function()
		show(false)
	end)

	return { hover = hover, press = press }
end

return Resize
