--!strict
-- Stable semantic commands. UI bindings carry identity; they never replay GUI events.
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Types = require(script.Parent.Parent.Shared.Types)

local Registry = {}
Registry.__index = Registry
local roots: { [Instance]: any } = setmetatable({}, { __mode = "k" }) :: any

export type Option = { value: any, title: string, icon: string? }

export type NumberEdit = {
	value: number,
	detail: string,
	layouts: { Option }?,
	apply: (number, string?) -> (boolean, string?),
}

export type Outcome = {
	status: "Applied" | "Unchanged" | "Opened" | "Pending" | "Failed",
	message: string?,
	undo: boolean?,
}

export type Command = {
	id: string,
	title: string,
	hint: string?,
	icon: string?,
	thumbnail: string?,
	thumbnailTint: Color3?,
	gradientThumbnail: { Types.ColorPoint }?,
	group: string,
	kind: "action" | "toggle" | "choice",
	poll: (any, any?) -> (boolean, string?),
	run: (any, any?) -> (boolean | Outcome)?,
	value: ((any) -> any)?,
	options: { Option }?,
	numberEdit: (() -> NumberEdit?)?,
	formatValue: ((any) -> string)?,
	shortcut: string?,
	removed: boolean?,
}

export type Binding = {
	id: string,
	value: any?,
	eligible: boolean,
	title: string,
	role: string?,
	reason: string?,
}

export type Registry = typeof(setmetatable({
	commands = {} :: { [string]: Command },
	bindings = {} :: { [GuiObject]: Binding },
	pending = {} :: { [GuiObject]: any },
	inactive = {} :: { [string]: boolean },
	context = nil :: any,
	resolve = nil :: ((string) -> Command?)?,
	revision = 0,
	closed = false,
}, Registry))

function Registry.new(context: () -> any): Registry
	return setmetatable({
		commands = {},
		bindings = setmetatable({}, { __mode = "k" }) :: any,
		pending = setmetatable({}, { __mode = "k" }) :: any,
		context = context,
		resolve = nil,
		inactive = {},
		revision = 0,
		closed = false,
	}, Registry)
end

function Registry.attach(root: Instance, registry: Registry)
	roots[root] = registry
end

function Registry.of(object: Instance?): Registry?
	local current = object
	while current do
		if roots[current] then
			return roots[current]
		end

		current = current.Parent
	end

	return nil
end

function Registry.tag(object: GuiObject, id: string, value: any?)
	object:SetAttribute("PFXCommandId", id)
	local registry = Registry.of(object)
	if registry then
		if registry.commands[id] then
			registry:bind(object, id, value)
		else
			registry.pending[object] = { id = id, value = value }
		end
	end
end

function Registry.lookup(self: Registry, id: string): Command?
	return self.commands[id] or (if self.resolve then self.resolve(id) else nil)
end

function Registry.quickEligible(id: string): boolean
	return id ~= "Settings.Close"
		and id ~= "Mouse.Builtins"
		and id ~= "Diagnostics"
		and not id:match("^Settings%.Diagnostics")
		and not id:match("%.ResetAll$")
		and not id:match("^Example%.")
end

function Registry.register(self: Registry, command: Command, owner: any?)
	assert(not self.closed and command.id ~= "" and command.title ~= "", "Invalid command identity")
	assert(
		not self.commands[command.id] or self.inactive[command.id],
		"Duplicate command identity: " .. command.id
	)

	self.inactive[command.id] = nil
	assert(command.kind ~= "choice" or (command.options and #command.options > 0), "Choice has no options")
	self.commands[command.id] = command

	if owner then
		owner:addCleanup(function()
			if self.closed or self.commands[command.id] ~= command then
				return
			end

			-- Keep a catalog entry for a known but unmounted layout. Drop all
			-- callbacks that captured its destroyed controls and binding.
			local dormant = table.clone(command)
			local reason = command.title
			dormant.poll = function()
				return false, reason
			end

			dormant.run = function()
				return false
			end

			dormant.value = nil
			self.commands[command.id] = dormant
			self.inactive[command.id] = true
			self.revision += 1
		end)
	end

	for object, pending in self.pending do
		if pending.id == command.id then
			self:bind(object, pending.id, pending.value)
			self.pending[object] = nil
		end
	end

	self.revision += 1
end

function Registry.bind(self: Registry, object: GuiObject, id: string, value: any?)
	local command = assert(self.commands[id], "Unregistered UI command: " .. id)
	local eligible = Registry.quickEligible(id)
	self.bindings[object] = {
		id = id,
		value = value,
		eligible = eligible,
		title = command.title,
		role = if eligible then nil else "Helper",
	}

	object:SetAttribute("PFXCommandId", id)
	object:SetAttribute("PFXQuickEligible", eligible)
end

function Registry.exclude(self: Registry, object: GuiObject, title: string, role: string)
	assert(
		role == "Number"
			or role == "Slider"
			or role == "Label"
			or role == "Image"
			or role == "Drag"
			or role == "Text"
			or role == "Helper"
			or role == "SessionImage"
			or role == "EmitterTrack",
		"Ineligible role is not in the approved contract"
	)

	local id = "Surface." .. role
	self.bindings[object] = { id = id, eligible = false, title = title, role = role }
	object:SetAttribute("PFXCommandId", id)
	object:SetAttribute("PFXQuickEligible", false)
end

function Registry.binding(self: Registry, object: Instance?): Binding?
	local current = object
	local passive: Binding? = nil

	while current do
		if current:IsA("GuiObject") and self.bindings[current] then
			local binding = self.bindings[current]
			if type(binding.value) == "function" then
				local captured = table.clone(binding)
				captured.value = binding.value()
				return captured
			end

			return binding
		end

		local pending = if current:IsA("GuiObject") then self.pending[current] else nil
		if pending then
			local command = self:lookup(pending.id)
			if command then
				return { id = command.id, value = pending.value, eligible = true, title = command.title }
			end
		end

		if not passive and (current:IsA("TextLabel") or current:IsA("ImageLabel")) then
			local role = if current:IsA("TextLabel") then "Label" else "Image"
			local title = if current:IsA("TextLabel") and current.Text ~= ""
				then current.Text
				else current.Name
			passive = { id = "Surface." .. role, eligible = false, title = title, role = role }
		end

		current = current.Parent
	end

	return passive
end

function Registry.pollResolved(self: Registry, ctx: any, command: Command?, value: any?): (boolean, string?)
	if self.closed or not command then
		return false, nil
	end

	if command.kind == "choice" and value ~= nil then
		local found = false

		for _, option in ipairs(command.options or {}) do
			if option.value == value then
				found = true
				break
			end
		end

		if not found then
			return false, nil
		end
	end

	local ok, allowed, reason = pcall(command.poll, ctx, value)
	return ok and allowed == true, if ok then reason else tostring(allowed)
end

function Registry.poll(self: Registry, id: string, value: any?): (boolean, string?)
	return self:pollResolved(self.context(), self:lookup(id), value)
end

function Registry.run(self: Registry, id: string, value: any?): (boolean, string?, Outcome?)
	local ctx, command = self.context(), self:lookup(id)
	local allowed, reason = self:pollResolved(ctx, command, value)
	if not allowed or not command then
		return false, reason, nil
	end

	local ok, result = pcall(command.run, ctx, value)
	if not ok then
		return false, ErrorText.clean(result), nil
	end

	if type(result) == "table" then
		return result.status ~= "Failed", result.message, result
	end

	return result ~= false, nil, nil
end

function Registry.titleResolved(command: Command?, value: any?): string?
	if not command then
		return nil
	end

	if command.kind == "choice" and value ~= nil then
		for _, option in ipairs(command.options or {}) do
			if option.value == value then
				return command.title .. ": " .. option.title
			end
		end

		return nil
	end

	if command.formatValue and value ~= nil then
		return command.title .. ": " .. command.formatValue(value)
	end

	return command.title
end

function Registry.title(self: Registry, id: string, value: any?): string?
	return Registry.titleResolved(self:lookup(id), value)
end

local function visible(object: GuiObject): boolean
	local node: Instance? = object
	while node do
		if node:IsA("GuiObject") and not node.Visible then
			return false
		end

		node = node.Parent
	end

	return true
end

-- Most controls already own a semantic handler. Register that handler beside
-- the control, and drop transient commands when its scoped owner goes away.
function Registry.control(
	button: GuiButton,
	scope: any,
	id: string,
	title: string,
	group: string,
	icon: string?,
	run: () -> ...any,
	available: (() -> boolean)?
)
	local registry = Registry.of(button)
	if not registry then
		return
	end

	local command: Command = {
		id = id,
		title = title,
		group = group,
		icon = icon,
		kind = "action",

		poll = function()
			local ok = button.Parent ~= nil and button.Active and (not available or available())
			return ok, if ok then nil else tostring(button:GetAttribute("Hint") or title)
		end,

		run = function()
			return run() ~= false
		end,
	}

	registry:register(command)
	registry:bind(button, id)

	scope:addCleanup(function()
		if registry.commands[id] == command then
			registry.commands[id] = nil
			registry.revision += 1
		end
	end)
end

function Registry.options(
	parent: GuiObject,
	id: string,
	title: string,
	group: string,
	buttons: any,
	options: { Option },
	choose: (string) -> ...any,
	current: () -> string?,
	available: (() -> boolean)?,
	owner: any?
)
	local registry = Registry.of(parent)
	if not registry then
		return
	end

	registry:register({
		id = id,
		title = title,
		group = group,
		kind = "choice",
		options = options,

		poll = function(ctx, value)
			local allowed = (group ~= "Emitter" or ctx.module == "Emitter")
				and (if available then available() else ctx.settingsWritable ~= false)
				and (value == nil or (buttons[value] ~= nil and buttons[value].Active))

			return allowed, if allowed then nil else title
		end,

		value = current,

		run = function(_, value)
			return type(value) == "string" and choose(value) ~= false
		end,
	}, owner)

	for value, button in buttons do
		registry:bind(button, id, value)
	end
end

function Registry.inventory(self: Registry, root: Instance): { string }
	local missing = {}

	for _, object in root:GetDescendants() do
		if object:IsA("GuiButton") and visible(object) then
			local binding = self:binding(object)
			if not binding or (binding.eligible and not self:lookup(binding.id)) then
				table.insert(missing, object:GetFullName())
			end
		end
	end

	table.sort(missing)
	return missing
end

function Registry.close(self: Registry)
	self.closed = true
	self.resolve = nil
	table.clear(self.commands)
	table.clear(self.bindings)
	table.clear(self.pending)
	table.clear(self.inactive)

	for root, registry in roots do
		if registry == self then
			roots[root] = nil
		end
	end
end

return Registry
