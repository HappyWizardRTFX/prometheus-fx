--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Input = require(script.Parent.InputAdapter)
local Resize = require(script.Parent.PopupResize)
local PopupScale = require(script.Parent.PopupScale)
local Action = require(script.Parent.ActionLease)
local Tooltip = require(script.Parent.Tooltip)

local Confirm = {}

type Reply = (boolean) -> boolean?
type Anchor = GuiObject | Vector2 | "Pointer"

local function build(input: Input.Input)
	local scope = input.scope
	local parent = input.root.Parent
	local shield = Gui.frame(
		if parent and (parent:IsA("GuiObject") or parent:IsA("LayerCollector")) then parent else input.root,
		{
			Name = "ConfirmationShield",
			Size = UDim2.fromScale(1, 1),
			Visible = false,
			Active = true,
			InputSink = Enum.InputSink.All,
			BackgroundColor3 = Gui.colors.black,
			BackgroundTransparency = 0.45,
			ZIndex = 150,
		}
	)

	scope:own(shield)

	local frame = Gui.frame(shield, {
		Name = "Confirmation",
		Active = true,
		Visible = false,
		ClipsDescendants = true,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		ZIndex = 151,
	})
	Gui.corner(frame, 7)
	Gui.stroke(frame, Gui.tint("border", Gui.colors.border))

	local title = Gui.label(frame, {
		Name = "Question",
		Text = "",
		Position = UDim2.fromOffset(14, 7),
		Size = UDim2.new(1, -44, 0, 25),
		TextSize = 17,
		Font = Enum.Font.GothamBold,
		RichText = false,
		ZIndex = 153,
	})

	local body = Gui.label(frame, {
		Name = "Explanation",
		Text = "",
		Position = UDim2.fromOffset(14, 42),
		Size = UDim2.new(1, -28, 1, -98),
		TextSize = 14,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		RichText = false,
		ZIndex = 153,
	})

	local yes = Gui.button(frame, "", {
		Name = "ConfirmAction",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -14, 1, -14),
		Size = UDim2.fromOffset(126, 32),
		TextSize = 13,
		BackgroundColor3 = Gui.tint("selection", require(script.Parent.DesignTokens).colors.selFill),
		ZIndex = 157,
	})

	local no = Gui.button(frame, "Cancel", {
		Name = "Cancel",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -148, 1, -14),
		Size = UDim2.fromOffset(78, 32),
		TextSize = 13,
		ZIndex = 157,
	})

	Gui.corner(yes, 5)
	Gui.corner(no, 5)
	Tooltip.attach(yes, "Confirm — Go ahead with this change.", scope)
	Tooltip.attach(no, "Cancel — Close without changing anything.", scope)

	local size = Vector2.new(360, 180)
	local readSize: (() -> Vector2)? = nil
	local saveSize: ((Vector2) -> ())? = nil
	local sizing = Resize.new(shield, frame, scope, input, function()
		return if readSize then readSize() else size
	end, function(nextSize)
		size = nextSize

		if saveSize then
			saveSize(size)
		end
	end, nil, nil, Vector2.new(320, 160))
	PopupScale.attach(frame, input.root, scope, sizing.reconcile, Vector2.new(320, 160))

	local move = sizing.handles.Move
	move.Position, move.Size = UDim2.fromOffset(0, 0), UDim2.new(1, 0, 0, 34)

	local function place(anchor: Anchor?)
		yes.Position, no.Position = UDim2.new(1, -14, 1, -14), UDim2.new(1, -148, 1, -14)
		local scale = PanelScale.scaleOf(frame) / PanelScale.scaleOf(shield)
		local cursor = input:position(shield)
		local host = PanelScale.logicalSize(shield)
		local origin = Vector2.new(host.X / 2, host.Y / 3)
		local extent = Vector2.zero

		if anchor == "Pointer" then
			origin = cursor
		elseif typeof(anchor) == "Vector2" then
			origin = PanelScale.toLocal(anchor, shield)
		elseif anchor and anchor.Parent then
			origin = PanelScale.logicalPosition(anchor, shield)
			extent = PanelScale.logicalSize(anchor, shield)
		end

		sizing.place(function(extentPx)
			local function clampX(x: number)
				return math.clamp(x, 8, math.max(8, host.X - extentPx.X - 8))
			end

			local function clampY(y: number)
				return math.clamp(y, 8, math.max(8, host.Y - extentPx.Y - 8))
			end

			local x = clampX(
				if not anchor
					then origin.X - extentPx.X / 2
					elseif origin.X + extent.X / 2 >= host.X / 2 then origin.X + extent.X - extentPx.X
					else origin.X
			)

			local below = origin.Y + extent.Y + 8
			local y = clampY(if below + extentPx.Y <= host.Y - 8 then below else origin.Y - 8 - extentPx.Y)

			local function covers(px: number, py: number): boolean
				local dx, dy = px + extentPx.X - cursor.X, py + extentPx.Y - cursor.Y
				return dx >= 14 * scale and dx <= 140 * scale and dy >= 14 * scale and dy <= 46 * scale
			end

			if covers(x, y) then
				local down, up =
					clampY(cursor.Y - extentPx.Y + 46 * scale + 2),
					clampY(cursor.Y - extentPx.Y + 14 * scale - 2)
				if not covers(x, down) then
					y = down
				elseif not covers(x, up) then
					y = up
				else
					local right, left =
						clampX(cursor.X - extentPx.X + 140 * scale + 2),
						clampX(cursor.X - extentPx.X + 14 * scale - 2)
					if not covers(right, y) then
						x = right
					elseif not covers(left, y) then
						x = left
					else
						yes.Position, no.Position = UDim2.new(1, -98, 1, -14), UDim2.new(1, -14, 1, -14)

						-- In a completely filled host, put the action on the opposite side.
						yes.AnchorPoint = Vector2.new(0, 1)
						yes.Position = UDim2.new(0, 14, 1, -14)
					end
				end
			end

			return Vector2.new(x, y)
		end)
	end

	input:addModal(shield, frame)
	local owner: Instance? = nil
	local reply: Reply? = nil
	local epoch = 0
	local function close()
		epoch += 1
		owner, reply = nil, nil
		frame.Visible, shield.Visible = false, false
	end

	local function finish(accepted: boolean): boolean
		local respond = reply
		if not respond then
			return false
		end

		close()
		return respond(accepted) ~= false
	end

	local leaseOwner = { closed = false, message = "", emit = function() end }
	local function bind(button: TextButton, accept: boolean)
		return Action.bind(button, scope, input, function()
			return { owner = leaseOwner, epoch = epoch, revision = epoch }
		end, function()
			return epoch
		end, function()
			return owner ~= nil
		end, function()
			return finish(accept)
		end)
	end

	bind(yes, true)
	bind(no, false)

	local function key(name: string): boolean
		if not owner then
			return false
		end

		if name == "Escape" then
			finish(false)
		elseif name == "Return" or name == "KeypadEnter" then
			finish(true)
		end

		return true
	end

	local function route(event: InputObject): boolean
		if input.consumedKeys[event] then
			return true
		end

		if not owner then
			return false
		end

		if event.UserInputType == Enum.UserInputType.Keyboard then
			input:consumeKey(event)
			key(event.KeyCode.Name)
		elseif
			Input.isPress(event.UserInputType)
			and not input:pressConsumed(event)
			and not input:inside(frame)
		then
			input:blockPress(event)
			finish(false)
		end

		return true
	end

	local surfaces: { GuiObject } = { shield, frame, yes, no }
	for _, surface in surfaces do
		scope:track(surface.InputBegan:Connect(route))
	end

	scope:addCleanup(function()
		close()
		input.modals[shield] = nil
		leaseOwner.closed = true
	end)

	return {
		shield = shield,
		frame = frame,
		title = title,
		body = body,
		accept = yes,
		cancel = no,
		sizing = sizing,
		finish = finish,
		key = key,
		route = route,

		storage = function(read: () -> Vector2, save: (Vector2) -> ())
			readSize, saveSize = read, save
		end,

		owns = function(source: Instance): boolean
			return owner == source
		end,

		dismiss = function(source: Instance)
			if owner == source then
				close()
			end
		end,

		show = function(
			source: Instance,
			question: string,
			explanation: string,
			action: string,
			callback: Reply,
			anchor: Anchor?,
			warning: string?
		): boolean
			if owner then
				return false
			end

			epoch += 1
			owner, reply = source, callback
			title.Text, body.Text, yes.Text = question, explanation, action
			body.RichText = warning ~= nil

			if warning then
				local function escaped(value: string): string
					return (value:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
				end

				body.Text = escaped(explanation)
					.. '\n<font color="#'
					.. require(script.Parent.DesignTokens).presets.dangerText:ToHex()
					.. '">'
					.. escaped(warning)
					.. "</font>"
			end

			shield.Visible, frame.Visible = true, true
			yes.AnchorPoint = Vector2.new(1, 1)
			place(anchor)

			return true
		end,
	}
end

export type Dialog = typeof(build(nil :: any))

local dialogs: { [Input.Input]: Dialog } = setmetatable({}, { __mode = "k" }) :: any
function Confirm.get(input: Input.Input): Dialog
	local existing = dialogs[input]
	if existing then
		return existing
	end

	local new = build(input)
	dialogs[input] = new

	input.scope:addCleanup(function()
		dialogs[input] = nil
	end)

	return new
end

function Confirm.route(input: Input.Input, event: InputObject): boolean
	local dialog = dialogs[input]
	return dialog ~= nil and dialog.route(event)
end

return Confirm
