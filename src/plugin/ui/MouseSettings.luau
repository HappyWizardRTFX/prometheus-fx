--!strict
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Context = require(script.Parent.mousesettings.Context)
local State = require(script.Parent.mousesettings.State)
local Conflicts = require(script.Parent.mousesettings.Conflicts)
local Pills = require(script.Parent.mousesettings.Pills)
local Building = require(script.Parent.mousesettings.Building)
local Rendering = require(script.Parent.mousesettings.Rendering)
local Recording = require(script.Parent.mousesettings.Recording)
local Interface = require(script.Parent.mousesettings.Interface)

local Mouse = {}

function Mouse.new(
	page: ScrollingFrame,
	scope: Scope.Scope,
	prefs: any,
	add: (GuiObject, number) -> (),
	invoke: (string, any?) -> boolean,
	examples: any,
	hint: (GuiObject, string) -> (),
	redraw: () -> (),
	input: Input.Input?,
	diagnostics: TextButton
)
	local mouse = Context.new({
		page = page,
		scope = scope,
		prefs = prefs,
		add = add,
		invoke = invoke,
		examples = examples,
		hint = hint,
		redraw = redraw,
		input = input,
		diagnostics = diagnostics,
	})

	State.create(mouse)
	Conflicts.create(mouse)
	Pills.create(mouse)
	Building.create(mouse)
	Rendering.create(mouse)
	Recording.create(mouse)
	return Interface.create(mouse)
end

return Mouse
