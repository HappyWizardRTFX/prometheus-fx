--!strict
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)

local Drawing = {}

type Props = { [string]: any }
type Slot = { object: GuiObject, props: Props, active: boolean }
type Pool = { slots: { Slot }, used: number }

local function same(previous: any, value: any): boolean
	return previous == value
		or (
			type(previous) == "table"
			and type(value) == "table"
			and value.themeToken ~= nil
			and previous.themeToken == value.themeToken
			and previous.base == value.base
			and previous.guards == value.guards
		)
end

function Drawing.new(picture: Frame, scope: Scope.Scope, hint: (TextButton, string, Scope.Scope?) -> ())
	local pools: { [Instance]: { [string]: Pool } } = {}
	local list: { Pool } = {}
	local actions: { [TextButton]: boolean } = {}
	local corners: { [GuiObject]: UICorner } = {}
	local gradients: { [GuiObject]: UIGradient } = {}
	local ownerKey = ""
	local lifetime = Scope.new()
	local function retireActions()
		lifetime:destroy()
		table.clear(actions)
		table.clear(list)

		for parent, byRole in pools do
			for role, pool in byRole do
				if parent == picture and not string.find(role, "TextButton/", 1, true) then
					table.insert(list, pool)
				else
					for _, slot in pool.slots do
						corners[slot.object], gradients[slot.object] = nil, nil
						slot.object:Destroy()
					end

					byRole[role] = nil
				end
			end

			if parent ~= picture then
				pools[parent] = nil
			end
		end
	end

	scope:addCleanup(function()
		lifetime:destroy()
		picture:ClearAllChildren()
		table.clear(pools)
		table.clear(list)
		table.clear(actions)
		table.clear(corners)
		table.clear(gradients)
	end)

	local function begin(key: string)
		-- Retire the captures of old tracks. The axis, tick labels and other
		-- drawing-only objects can serve the next configuration.
		if key ~= ownerKey then
			retireActions()
			lifetime = Scope.new()
			ownerKey = key
		end

		for _, pool in list do
			pool.used = 0
		end
	end

	local function get(parent: GuiObject, class: string, props: Props, caption: string?): GuiObject
		local name = props.Name or class
		local byRole = pools[parent]
		if not byRole then
			local fresh: { [string]: Pool } = {}
			pools[parent] = fresh
			byRole = fresh
		end

		local role = class .. "/" .. name
		local pool = byRole[role]
		if not pool then
			local fresh: Pool = { slots = {}, used = 0 }
			byRole[role] = fresh
			table.insert(list, fresh)
			pool = fresh
		end

		pool.used += 1
		local slot = pool.slots[pool.used]
		if not slot then
			local object: GuiObject

			if class == "Frame" then
				object = Gui.frame(parent, props)
			elseif class == "TextLabel" then
				object = Gui.label(parent, props)
			else
				object = Gui.button(parent, caption or "", props)
			end

			table.insert(pool.slots, { object = object, props = props, active = true })
			return object
		end

		local o = slot.object

		if not slot.active then
			o.Name = name
			o.Visible = true
			slot.active = true
		end

		local target: any = o

		for key, value in props do
			if same(slot.props[key], value) then
				continue
			end

			if key == "TextMinimum" then
				Gui.textMinimum(o, value)
			elseif key == "BackgroundColor3" then
				Gui.paint(o, key, value)
			else
				target[key] = value
			end
		end

		if caption ~= nil and o:IsA("TextButton") and o.Text ~= caption then
			o.Text = caption
		end

		slot.props = props
		return o
	end

	local function finish()
		for _, pool in list do
			for i = pool.used + 1, #pool.slots do
				local slot = pool.slots[i]
				if slot.active then
					slot.object.Visible = false
					slot.object.Name = "UnusedTimelineElement"
					slot.object:SetAttribute("BurstIndex", nil)
					slot.active = false
				end
			end
		end
	end

	return {
		begin = begin,
		finish = finish,

		frame = function(parent: GuiObject, props: Props): Frame
			return get(parent, "Frame", props, nil) :: Frame
		end,

		label = function(parent: GuiObject, props: Props): TextLabel
			return get(parent, "TextLabel", props, nil) :: TextLabel
		end,

		button = function(parent: GuiObject, caption: string, props: Props): TextButton
			return get(parent, "TextButton", props, caption) :: TextButton
		end,

		corner = function(o: GuiObject, radius: number)
			local old = corners[o]
			if old then
				old.CornerRadius = UDim.new(0, radius)
				return
			end

			local fresh = Instance.new("UICorner")
			fresh.CornerRadius = UDim.new(0, radius)
			fresh.Parent = o
			corners[o] = fresh
		end,

		gradient = function(o: GuiObject, first: number, last: number)
			local gradient = gradients[o] or Instance.new("UIGradient")
			gradient.Transparency = NumberSequence.new(first, last)

			if not gradients[o] then
				gradient.Parent = o
				gradients[o] = gradient
			end
		end,

		bind = function(button: TextButton, callback: (InputObject?) -> (), tip: string?)
			if actions[button] then
				if button:GetAttribute("Hint") ~= tip then
					button:SetAttribute("Hint", tip)
				end

				return
			end

			actions[button] = true
			local owner = lifetime
			owner:track(button.Activated:Connect(function(event)
				if not owner.destroyed and button.Parent and button.Visible then
					callback(event)
				end
			end))

			if tip then
				hint(button, tip, owner)
			end
		end,
	}
end

return Drawing
