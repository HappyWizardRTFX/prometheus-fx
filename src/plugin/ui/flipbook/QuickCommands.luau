--!strict
-- The commands that Quick Favorites can run.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Properties = require(script.Parent.Parent.Parent.studio.FlipbookProperties)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local QuickCommands = {}

-- Registers the commands.
function QuickCommands.create(flip: Context.Context)
	local scope = flip.scope
	local input = flip.input
	local ports = flip.ports
	local menu = flip.menu
	local layoutsByName = flip.layoutsByName
	local gridChoices = flip.gridChoices
	local columnsBox = flip.columnsBox
	local rowsBox = flip.rowsBox
	local bothBox = flip.bothBox
	local speedBox = flip.speedBox
	local focusField = flip.focusField

	local registry = Registry.of(menu)

	local function canQuick(): boolean
		return menu.Visible and not input:modalBlocked(menu)
	end
	flip.canQuick = canQuick

	local function eligible(): boolean
		return flip.showing and input.widget.Enabled
	end

	local function quickPoll(action: string): (boolean, string?)
		if ports.quick then
			return ports.quick.poll(action)
		end

		return eligible(), nil
	end
	flip.quickPoll = quickPoll

	local function openForQuick(): boolean
		return not ports.quick or ports.quick.open()
	end
	flip.openForQuick = openForQuick

	Registry.options(
		menu,
		"Texture.FlipbookGrid",
		"Flipbook layout",
		"Texture",
		flip.optionButtons,
		gridChoices,
		function(value)
			if value == "Custom" then
				return openForQuick() and focusField(columnsBox)
			end

			return if ports.quick
				then ports.quick.apply({ layout = layoutsByName[value] })
				else flip.choose(layoutsByName[value])
		end,
		function()
			return if ports.quick then ports.quick.current() else flip.state.FlipbookLayout.Name
		end,
		function()
			return quickPoll("Grid")
		end,
		scope
	)

	if registry then
		local animatedChoices = { gridChoices[2], gridChoices[3], gridChoices[4] }
		registry:exclude(flip.grip, "Resize Layout", "Drag")

		for _, box in { columnsBox, rowsBox, bothBox, speedBox } do
			local id = "Texture.Flipbook" .. box.Name

			local function numberEdit(): Registry.NumberEdit?
				local quick = ports.quick
				if not quick then
					return nil
				end

				local source, apply = quick.capture()
				if not source or not apply then
					return nil
				end

				local x, y = Properties.grid(source)
				local isSpeed = box == speedBox
				local needsLayout = isSpeed and x * y <= 1

				return {
					value = if isSpeed
						then Properties.speed(source.FlipbookFramerate)
						elseif box == rowsBox then source.FlipbookSizeY
						else source.FlipbookSizeX,
					detail = if isSpeed then "Frames per second" else "Whole number from 1 to 64",
					layouts = if needsLayout then animatedChoices else nil,

					apply = function(n, layoutName)
						if isSpeed then
							local chosenLayout = if needsLayout and layoutName
								then layoutsByName[layoutName]
								else nil
							if
								needsLayout
								and (
									not chosenLayout
									or chosenLayout == Helpers.layouts.None
									or chosenLayout == Helpers.layouts.Custom
								)
							then
								return false, "Choose an animated layout first."
							end

							return apply({
								layout = chosenLayout,
								speed = math.max(0, n),
							})
						end

						local axis = Helpers.axisValue(n)

						return apply({
							layout = Helpers.layouts.Custom,
							columns = if box ~= rowsBox then axis else nil,
							rows = if box ~= columnsBox then axis else nil,
						})
					end,
				}
			end

			registry:register({
				id = id,
				title = (if box == bothBox then "Set both grid dimensions" else "Flipbook " .. box.Name),
				group = "Texture",
				icon = "LayoutCards",
				kind = "action",
				numberEdit = if ports.quick then numberEdit else nil,

				poll = function()
					return quickPoll(box.Name)
				end,

				run = function()
					return not ports.quick and focusField(box)
				end,
			}, scope)

			registry:bind(box, id)

			if box == bothBox then
				registry:bind(flip.multiply, id)
			end
		end
	end
end

return QuickCommands
