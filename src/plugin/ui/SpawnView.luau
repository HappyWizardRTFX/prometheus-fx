--!strict
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Binding = require(script.Parent.Parent.studio.SpawnBinding)
local PageContext = require(script.Parent.spawnpage.PageContext)
local Body = require(script.Parent.spawnpage.Body)
local State = require(script.Parent.spawnpage.State)
local Playing = require(script.Parent.spawnpage.Playing)
local HeaderBar = require(script.Parent.spawnpage.HeaderBar)
local GamePanel = require(script.Parent.spawnpage.GamePanel)
local Rows = require(script.Parent.spawnpage.Rows)
local RepairPanel = require(script.Parent.spawnpage.RepairPanel)
local Timer = require(script.Parent.spawnpage.Timer)
local FieldLayouts = require(script.Parent.spawnpage.FieldLayouts)
local Rendering = require(script.Parent.spawnpage.Rendering)
local Connecting = require(script.Parent.spawnpage.Connecting)
local Interface = require(script.Parent.spawnpage.Interface)

local View = {}

export type Options = PageContext.Options

function View.new(
	parent: Instance,
	scope: Scope.Scope,
	input: Input.Input,
	binding: Binding.Binding,
	options: Options
)
	local page = PageContext.new({
		parent = parent,
		scope = scope,
		input = input,
		binding = binding,
		options = options,
	})

	Body.create(page)
	State.create(page)
	Playing.create(page)
	HeaderBar.create(page)
	GamePanel.create(page)
	Rows.create(page)
	RepairPanel.create(page)
	Timer.create(page)
	FieldLayouts.create(page)
	Rendering.create(page)
	Connecting.create(page)
	return Interface.create(page)
end

return View
