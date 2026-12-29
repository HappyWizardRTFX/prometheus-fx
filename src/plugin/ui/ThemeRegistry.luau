--!strict
local DarkInk = require(script.Parent.ThemeTokens).dark
local Tint = require(script.Parent.Parent.editor.ThemeTint)
local Defaults = require(script.Parent.Parent.editor.NewEffectDefaults)
local StudioPalette = require(script.Parent.StudioPalette)
local Context = require(script.Parent.themeregistry.Context)
local State = require(script.Parent.themeregistry.State)
local ReadableColors = require(script.Parent.themeregistry.ReadableColors)
local Painting = require(script.Parent.themeregistry.Painting)
local Reconciling = require(script.Parent.themeregistry.Reconciling)
local Interface = require(script.Parent.themeregistry.Interface)
local Closing = require(script.Parent.themeregistry.Closing)
local Helpers = require(script.Parent.themeregistry.Helpers)

local Registry = {}

export type ColorRef = Context.ColorRef

export type Controller = Context.Controller

Registry.allowed = Helpers.allowed
Registry.accentTokens = Helpers.accentTokens

function Registry.ref(
	token: string,
	base: Color3,
	requirements: { Tint.Guard }?,
	authored: boolean?
): ColorRef
	assert(
		(Helpers.allowed :: { [string]: boolean })[token]
			or StudioPalette.light[token]
			or (Helpers.accentTokens :: { [string]: boolean })[token],
		"Unknown theme token: " .. token
	)

	return { themeToken = token, base = base, guards = requirements, authored = authored }
end

local function find(object: Instance): Controller?
	local current: Instance? = object
	while current do
		local owner = Helpers.owners[current]
		if owner then
			return owner
		end

		current = current.Parent
	end

	return nil
end

function Registry.paint(object: Instance, property: string, value: Color3 | ColorRef)
	local owner = find(object)
	if owner then
		owner.paint(object, property, value)
	else
		Helpers.assign(
			object,
			property,
			if typeof(value) == "Color3" then value :: Color3 else (value :: ColorRef).base
		)
	end
end

function Registry.invalidate(object: Instance, mode: string?)
	local owner = find(object)
	if owner and (not mode or owner.mode() == mode) then
		owner.invalidate()
	end
end

function Registry.textMinimum(object: Instance, minimum: number)
	assert(minimum == 3 or minimum == 4.5, "Text contrast policy must be 3 or 4.5")
	local owner = find(object)
	if owner then
		owner.textMinimum(object, minimum)
	end
end

function Registry.diagnostics(object: Instance): any
	local owner = find(object)
	return if owner then owner.stats() else nil
end

function Registry.observe(object: Instance, callback: () -> ()): RBXScriptConnection?
	local owner = find(object)
	return if owner then owner.changed:Connect(callback) else nil
end

function Registry.highlight(object: Instance): Color3
	local owner = find(object)
	return if owner then owner.accentColor() else DarkInk.accent
end

function Registry.new(
	root: Instance,
	initial: Defaults.Tint,
	studioPort: StudioPalette.Port?,
	absoluteContrast: boolean?
): Controller
	local registry = Context.new({
		root = root,
		initial = initial,
		studioPort = studioPort,
		absoluteContrast = absoluteContrast,
	})

	State.create(registry)
	ReadableColors.create(registry)
	ReadableColors.createSurface(registry)
	Painting.create(registry)
	Reconciling.create(registry)
	Interface.create(registry)
	return Closing.create(registry)
end

return Registry
