--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Types = require(script.Parent.Parent.Shared.Types)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Binding = require(script.Parent.PropertyBinding)
local ColorLighting = require(script.Parent.ColorLighting)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local History = require(script.Parent.History)
local Metadata = require(script.Parent.AuthoringMetadata)
local EditorState = require(script.Parent.Parent.Runtime.EditorState)
local TextureOverrides = require(script.Parent.TextureOverrides)

local Target = {}

local Temporary = require(script.Parent.TemporaryPreview)

Target.__index = Target

export type Controller = typeof(setmetatable(
	{} :: {
		definition: Types.PropertyDefinition,
		session: Session.Session?,
		target: Instance?,
		colorLighting: ColorLighting.Controller?,
		brightnessObserver: typeof(ColorLighting.nativeObserver()),
		pinned: boolean,
		onChanged: () -> (),
	},
	Target
))

function Target.new(definition: Types.PropertyDefinition, onChanged: () -> ()): Controller
	return setmetatable({
		definition = definition,
		session = nil,
		target = nil,
		pinned = false,
		onChanged = onChanged,
		brightnessObserver = ColorLighting.nativeObserver(),
	}, Target)
end

function Target.release(self: Controller)
	if self.session then
		self.session:close()
		self.session = nil
	end
end

export type WrapBinding = (
	Instance,
	Types.PropertyDefinition,
	Session.PropertyBinding
) -> (Session.PropertyBinding, Session.History?)

function Target.bind(self: Controller, instance: Instance?, wrap: WrapBinding?): Session.Session?
	if Temporary.is(instance) then
		instance = nil
	end

	self:release()

	if instance ~= self.target then
		self.brightnessObserver.bind(nil, nil)
		self.colorLighting = nil
	end

	self.target = instance

	if instance then
		local binding
		local model = self.colorLighting
		if instance:IsA("ParticleEmitter") and not model then
			local fresh = ColorLighting.new(instance)
			model, self.colorLighting = fresh, fresh
			self.brightnessObserver.bind(instance, fresh)
		end

		if
			model
			and (
				self.definition.id == Definitions.Color.id
				or self.definition.id == Definitions.Brightness.id
			)
		then
			binding = model.bind(self.definition)
		else
			binding = Binding.new(instance, self.definition)
		end

		local history: Session.History? = nil

		if wrap then
			binding, history = wrap(instance, self.definition, binding)
		end

		local session = Session.new(self.definition, binding, history or History.new())
		session.onChanged = self.onChanged
		self.session = session
	end

	return self.session
end

function Target.close(self: Controller)
	self:release()
	self.brightnessObserver.close()
end

function Target.refresh(self: Controller)
	local s = self.session
	if s then
		s:reload()
	end
end

type AuthoredReader = (ParticleEmitter, string) -> (any, string?)

local function restoreCopy(source: Instance, copy: Instance, authored: AuthoredReader?)
	if source:IsA("ParticleEmitter") and copy:IsA("ParticleEmitter") then
		if authored then
			local properties: any = copy

			for _, property in { "Rate", "Enabled", "Lifetime" } do
				local value, issue = authored(source, property)
				assert(value ~= nil and not issue, issue or "Authored particle property unavailable")
				properties[property] = value
			end
		end

		if EditorState.preview(source) or EditorState.solo(source) then
			copy.Enabled = EditorState.authoredEnabled(source)
		end

		local display = TextureOverrides.copy(source)
		if display then
			copy.LocalTransparencyModifier = display.LocalTransparencyModifier
		end
	end

	local children = copy:GetChildren()
	local index = 0

	for _, child in source:GetChildren() do
		if child.Archivable then
			index += 1
			local clone = children[index]
			assert(
				clone and clone.ClassName == child.ClassName and clone.Name == child.Name,
				"The selected effect changed during copying."
			)

			restoreCopy(child, clone, authored)
		end
	end

	assert(index == #children, "The selected effect changed during copying.")
end

function Target.exportClean(
	self: Controller,
	authored: AuthoredReader?,
	selection: { Instance }?
): (Instance?, string?)
	local s = self.session
	if s and s.operation then
		return nil, "Finish the current edit before making a copy."
	end

	local picked: { Instance } = {}
	local selected: { [Instance]: boolean } = {}

	local targets: { Instance } = if selection and #selection > 0
		then selection
		else if self.target then { self.target } else {}
	for _, instance in targets do
		if
			instance.Parent
			and not selected[instance]
			and (
				instance:IsA("ParticleEmitter")
				or instance:IsA("Attachment")
				or (instance:IsA("BasePart") and not instance:IsA("Terrain"))
				or instance:IsA("Model")
			)
		then
			selected[instance] = true
			table.insert(picked, instance)
		end
	end

	if #picked == 0 then
		return nil, "Select an emitter, attachment, part or model to copy."
	end

	local copies: { { copy: Instance, source: Instance, parent: Instance } } = {}
	local history = History.new()
	local token: string? = nil
	local ok, err = pcall(function()
		for _, instance in picked do
			-- A selected ancestor already clones this subtree. A wide selection
			-- only needs one parent walk per item, in the original selection order.
			local parent = assert(instance.Parent, "The effect no longer has a parent.")
			local ancestor: Instance? = parent
			while ancestor and not selected[ancestor] do
				ancestor = ancestor.Parent
			end

			if not ancestor then
				local copy = assert(instance:Clone(), "The effect is not Archivable.")
				table.insert(copies, { copy = copy, source = instance, parent = parent })
				restoreCopy(instance, copy, authored)
				Metadata.strip(copy)
				copy.Name = instance.Name .. "_Export"
			end
		end

		token = assert(history.begin("PFX: Copy for the game"), "Finish the current Studio edit first.")

		for _, entry in copies do
			assert(entry.source.Parent == entry.parent, "The effect moved during copying.")
			entry.copy.Parent = entry.parent
		end
	end)

	if not ok then
		for _, entry in copies do
			pcall(entry.copy.Destroy, entry.copy)
		end

		if token then
			history.finish(token, false)
		end

		-- Keep the bound curve's status intact when reporting a copy error.
		return nil, ErrorText.clean(err)
	end

	if token then
		history.finish(token)
	end

	return if copies[1] then copies[1].copy else nil, nil
end

return Target
