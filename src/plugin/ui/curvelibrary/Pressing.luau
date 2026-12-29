--!strict
-- Presses on a curve.

local Context = require(script.Parent.Context)

local Pressing = {}

-- Creates press.
function Pressing.create(library: Context.Context)
	local input = library.input
	local ports = library.ports
	local list = library.list

	library.press = function(button: TextButton?, event: InputObject)
		local saveGesture = not button and input:matches("presetMenu", event, nil, list)
		local removeGesture = button ~= nil and input:matches("removePreset", event, nil, button)
		local restoreGesture = not button and input:matches("restorePresets", event, nil, list)
		local sort = button ~= nil and input:matches("sortPresets", event, "drag", button)
		if
			(not saveGesture and not removeGesture and not restoreGesture and not sort)
			or not ports.available()
			or input:isBlocked(event, button or list)
			or (input.active and input.state ~= "Wheel")
			or not ports.settle()
		then
			return
		end

		if not input:claimPress(event) then
			return
		end

		if saveGesture then
			library.openMenu("Save")
			return
		end

		library.closeMenu()
		local context = ports.context()
		if not library.read() or not library.current(context) then
			ports.message(library.rowError or "Curve library is unavailable")
			return
		end

		input:begin(event, list, library.move, library.finish, true, nil, true)
		library.drag = {
			id = if button then button:GetAttribute("PresetId") else nil,
			button = button,
			start = input:position(list),
			context = context,
			generation = library.generation,
			moved = false,
			canClick = removeGesture or restoreGesture,
			canSort = sort,
		}
	end
end

return Pressing
