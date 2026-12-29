--!strict
-- Clicks while the menu is open.
local Input = require(script.Parent.Parent.InputAdapter)
local Context = require(script.Parent.Context)

local Mouse = {}

-- Creates press.
function Mouse.create(quick: Context.Context)
	local input = quick.input
	local ports = quick.ports
	local registry = quick.registry
	local shield = quick.shield
	local handlers = quick.handlers

	local function press(event, hit)
		if not Input.isPress(event.UserInputType) then
			return false
		end

		if input:pressConsumed(event) then
			return true
		end

		local object = hit or ports.pick()

		if quick.opened then
			if
				Input.isPress(event.UserInputType)
				and input:matches("quickAdd", event, "click")
				and quick.source.root.Visible
			then
				if input:claimPress(event) then
					input:blockPress(event)
					quick.close()
				end

				return true
			end

			local node = object
			while node and node ~= quick.layer do
				if handlers[node] then
					return handlers[node](event)
				end

				node = node.Parent
			end

			for _, view in quick.live do
				if view.Visible and input:inside(view) then
					return false
				end
			end

			if input:claimPress(event) then
				input:blockPress(event)
				quick.close()
			end

			return true
		end

		if input.active or ports.typing() or not input:matches("quickAdd", event, "click") then
			return false
		end

		if not object or input:modalBlocked(object) then
			return false
		end

		local binding = registry:binding(object)
		if not binding or (ports.modal() and not ports.contextAllowed(object, binding)) then
			return false
		end

		ports.snapshot()
		binding = registry:binding(object)
		if
			not binding
			or input:modalBlocked(object)
			or (ports.modal() and not ports.contextAllowed(object, binding))
		then
			return false
		end

		if not input:claimPress(event) then
			return true
		end

		input:blockPress(event)
		quick.model:refresh()
		quick.openEpoch += 1
		quick.opened, shield.Visible, quick.main.root.Visible = true, true, false
		quick.anchor = input:position(quick.parent)
		quick.contextMenu(binding, quick.anchor + Vector2.new(2, 2), nil, object)

		return true
	end
	quick.press = press

	quick.scope:track(shield.InputBegan:Connect(function(event)
		if quick.opened then
			press(event, nil)
		end
	end))
end

return Mouse
