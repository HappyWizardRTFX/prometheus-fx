--!strict
local RunService = game:GetService("RunService")
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Temporary = require(script.Parent.TemporaryPreview)

local Resolver = {}
Resolver.__index = Resolver

export type Exclusion = { root: Instance, reason: string }

export type Result = {
	generation: number,
	roots: { Instance },
	areas: { Instance },
	members: { ParticleEmitter },
	membership: { [ParticleEmitter]: boolean },
	exclusions: { Exclusion },
	nodes: number,
	chunks: number,
	maxChunkSeconds: number,
}

export type Ports = {
	schedule: ((() -> ()) -> () -> ())?,
	chunk: number?,
	budgetSeconds: number?,
}

export type Control = { roots: { Instance }, withinWorkspace: { [Instance]: boolean } }
export type PreparedLeaves = { members: { ParticleEmitter }, membership: { [ParticleEmitter]: boolean } }
type Node = { object: Instance, descend: boolean }

type Work = {
	generation: number,
	roots: { Instance },
	areas: { Instance },
	areaMembership: { [Instance]: boolean },
	exclusions: { Exclusion },
	queue: { [number]: Node },
	head: number,
	tail: number,
	walked: { [Instance]: boolean },
	found: { [ParticleEmitter]: boolean },
	members: { ParticleEmitter },
	nodes: number,
	chunks: number,
	maxChunkSeconds: number,
	completed: (Result) -> (),
}

export type Resolver = typeof(setmetatable(
	{} :: {
		ports: Ports,
		closed: boolean,
		generation: number,
		work: Work?,
		last: Result?,
		scheduled: (() -> ())?,
		message: string,
	},
	Resolver
))

local function unique(objects: { Instance }): { Instance }
	local seen: { [Instance]: boolean } = {}
	local result = {}

	for _, object in objects do
		if not seen[object] then
			seen[object] = true
			table.insert(result, object)
		end
	end

	return result
end

function Resolver.same(a: { Instance }, b: { Instance }): boolean
	if a == b then
		return true
	end

	if #a == #b then
		local ordered = true

		for index, object in a do
			if b[index] ~= object then
				ordered = false
				break
			end
		end

		if ordered then
			return true
		end
	end

	local first, second = unique(a), unique(b)
	if #first ~= #second then
		return false
	end

	local members: { [Instance]: boolean } = {}

	for _, object in first do
		members[object] = true
	end

	for _, object in second do
		if not members[object] then
			return false
		end
	end

	return true
end

function Resolver.control(selected: { Instance }): Control
	local roots = unique(selected)
	local within: { [Instance]: boolean } = {}

	for _, object in roots do
		within[object] = object == workspace or object:IsDescendantOf(workspace)
	end

	return { roots = table.freeze(roots), withinWorkspace = table.freeze(within) }
end

function Resolver.compatible(control: Control, selected: { Instance }): boolean
	if Resolver.same(control.roots, selected) then
		return true
	end

	-- Studio removes destroyed/cut roots from Selection itself. That is scene
	-- pruning, not the user's deselection of a still-live selected object.
	local live = {}

	for _, object in control.roots do
		if not control.withinWorkspace[object] or object == workspace or object:IsDescendantOf(workspace) then
			table.insert(live, object)
		end
	end

	return Resolver.same(live, selected)
end

local function eligibleRoot(root: Instance, temporary: ((Instance?) -> boolean)?): string?
	local isTemporary: (Instance?) -> boolean = temporary or Temporary.is
	local emitter = root:IsA("ParticleEmitter")
	if not emitter and (root == workspace or root:IsA("Camera") or root:IsA("Terrain")) then
		return root.ClassName .. " cannot be used as a preview root."
	end

	if not root:IsDescendantOf(workspace) then
		return "Outside Workspace or removed."
	end

	if isTemporary(root) then
		return "Temporary preview objects are excluded."
	end

	if
		not emitter
		and not (root:IsA("BasePart") or root:IsA("Attachment") or root:IsA("Model") or root:IsA("Folder"))
	then
		return "Select an emitter, Part, Attachment, Model or Folder."
	end

	return nil
end

-- Frozen result arrays keep an identity-scoped index. Weak keys release it
-- with the result; mutable legacy/fixture arrays are re-indexed per call.
local areaIndexes: { [any]: { [Instance]: boolean } } = setmetatable({}, { __mode = "k" }) :: any

local function indexAreas(areas: { Instance }): { [Instance]: boolean }
	local index: { [Instance]: boolean } = {}

	for _, area in areas do
		index[area] = true
	end

	return index
end

local function inAreas(
	areas: { Instance },
	emitter: ParticleEmitter,
	known: { [Instance]: boolean }?,
	temporary: ((Instance?) -> boolean)?
): boolean
	local isTemporary: (Instance?) -> boolean = temporary or Temporary.is
	if not emitter:IsDescendantOf(workspace) or isTemporary(emitter) then
		return false
	end

	local index: { [Instance]: boolean } = known
		or (if table.isfrozen(areas) then areaIndexes[areas] else nil)
		or indexAreas(areas)

	if not known and table.isfrozen(areas) then
		areaIndexes[areas] = index
	end

	-- Matching a current ancestor proves both containment and that the selected
	-- area remains in Workspace. The temporary-ancestor guard above still wins.
	local cursor: Instance? = emitter
	while cursor and cursor ~= workspace do
		if index[cursor] then
			return true
		end

		cursor = cursor.Parent
	end

	return false
end

function Resolver.without(result: Result, removed: { [ParticleEmitter]: boolean }): Result
	local members = {}
	for _, source in result.members do
		if not removed[source] then
			table.insert(members, source)
		end
	end

	if #members == #result.members then
		return result
	end

	local membership = table.clone(result.membership)

	for source in removed do
		membership[source] = nil
	end

	local reduced = table.clone(result)
	reduced.members, reduced.membership = table.freeze(members), table.freeze(membership)
	return reduced
end

function Resolver.contains(result: Result, emitter: ParticleEmitter): boolean
	-- Area membership alone would silently add new descendants to a running batch.
	return result.membership[emitter] == true and inAreas(result.areas, emitter)
end

function Resolver.covers(roots: { Instance }, emitter: ParticleEmitter): boolean
	if not emitter:IsDescendantOf(workspace) or Temporary.is(emitter) then
		return false
	end

	for _, root in roots do
		if
			eligibleRoot(root) == nil
			and (root == emitter or (not root:IsA("ParticleEmitter") and emitter:IsDescendantOf(root)))
		then
			return true
		end
	end

	return false
end

function Resolver.title(result: Result): string
	return if #result.roots == 1 then result.roots[1].Name else "Selection"
end

function Resolver.new(ports: Ports?): Resolver
	return setmetatable({
		ports = ports or {},
		closed = false,
		generation = 0,
		work = nil,
		last = nil,
		scheduled = nil,
		message = "",
	}, Resolver)
end

function Resolver.cancel(self: Resolver)
	self.generation += 1
	local scheduled = self.scheduled
	local work = self.work
	self.work, self.last, self.scheduled = nil, nil, nil

	if work then
		table.clear(work.queue)
		table.clear(work.walked)
		table.clear(work.found)
		table.clear(work.members)
		table.clear(work.roots)
		table.clear(work.areas)
	end

	if scheduled then
		scheduled()
	end
end

local function schedule(work: () -> ()): () -> ()
	local connection = RunService.Heartbeat:Once(work)
	return function()
		connection:Disconnect()
	end
end

local function publish(
	self: Resolver,
	result: Result,
	areaMembership: { [Instance]: boolean },
	completed: (Result) -> ()
)
	areaIndexes[result.areas] = areaMembership
	table.freeze(result)
	self.work, self.last = nil, result

	local ok, problem = pcall(function()
		completed(result)
		return true
	end)
	if not ok and self.last == result then
		self.message = "Could not update emitter selection: " .. ErrorText.clean(problem)
	end
end

local function step(self: Resolver, work: Work)
	if self.closed or self.work ~= work or self.generation ~= work.generation then
		return
	end

	self.scheduled = nil
	local started, processed = os.clock(), 0
	local limit = math.clamp(self.ports.chunk or 64, 1, 256)
	local budget = math.max(0.0001, self.ports.budgetSeconds or 0.002)

	while work.head <= work.tail and processed < limit do
		if processed > 0 and os.clock() - started >= budget then
			break
		end

		local node = work.queue[work.head]
		work.queue[work.head] = nil
		work.head += 1
		processed += 1
		work.nodes += 1

		local object = node.object
		if not object:IsDescendantOf(workspace) or Temporary.marked(object) then
			continue
		end

		if object:IsA("ParticleEmitter") and not work.found[object] then
			work.found[object] = true
			table.insert(work.members, object)
		end

		if node.descend and not work.walked[object] then
			work.walked[object] = true

			for _, child in object:GetChildren() do
				work.tail += 1
				work.queue[work.tail] = { object = child, descend = true }
			end
		end
	end

	work.chunks += 1
	work.maxChunkSeconds = math.max(work.maxChunkSeconds, os.clock() - started)
	if self.closed or self.work ~= work or self.generation ~= work.generation then
		return
	end

	if work.head <= work.tail then
		local ownGeneration = work.generation
		local pending = true
		local stop = (self.ports.schedule or schedule)(function()
			pending = false

			if self.generation == ownGeneration then
				step(self, work)
			end
		end)

		if pending and self.work == work and self.generation == ownGeneration then
			self.scheduled = stop
		else
			stop()
		end

		return
	end

	local members, membership = {}, {}
	local temporary = Temporary.readScope(if #work.members > 2000 then workspace else nil)

	for _, emitter in work.members do
		if inAreas(work.areas, emitter, work.areaMembership, temporary) then
			table.insert(members, emitter)
			membership[emitter] = true
		end
	end

	local result: Result = {
		generation = work.generation,
		roots = table.freeze(work.roots),
		areas = table.freeze(work.areas),
		exclusions = table.freeze(work.exclusions),
		members = table.freeze(members),
		membership = table.freeze(membership),
		nodes = work.nodes,
		chunks = work.chunks,
		maxChunkSeconds = work.maxChunkSeconds,
	}

	table.clear(work.queue)
	table.clear(work.walked)
	table.clear(work.found)
	table.clear(work.members)
	publish(self, result, work.areaMembership, work.completed)
end

function Resolver.resolve(
	self: Resolver,
	selected: { Instance },
	completed: (Result) -> (),
	prepared: PreparedLeaves?
): number
	if self.closed then
		return self.generation
	end

	local previous = self.generation
	self:cancel()

	if self.closed or self.generation ~= previous + 1 then
		return self.generation
	end

	self.message = ""
	local started = os.clock()

	if prepared and #selected == #prepared.members then
		local temporary = Temporary.readScope(workspace)
		local matches = true

		-- A prepared roster is only reused when every native position still
		-- contains the same live, non-preview Workspace emitter.
		for index, emitter in prepared.members do
			if selected[index] ~= emitter or not emitter:IsDescendantOf(workspace) or temporary(emitter) then
				matches = false
				break
			end
		end

		if matches then
			local members, membership = prepared.members, prepared.membership

			-- Both prepared tables are frozen. The broader views only read
			-- members under the general Instance keys used by the resolver.
			local roots: { Instance } = members :: any
			local areaMembership: { [Instance]: boolean } = membership :: any
			publish(self, {
				generation = self.generation,
				roots = roots,
				areas = roots,
				exclusions = table.freeze({}),
				members = members,
				membership = membership,
				nodes = #members,
				chunks = 1,
				maxChunkSeconds = os.clock() - started,
			}, areaMembership, completed)

			return previous + 1
		end
	end

	local roots, areas, exclusions = unique(selected), {}, {}
	local areaMembership: { [Instance]: boolean } = {}
	local leaves: { ParticleEmitter } = {}
	local leafMembership: { [ParticleEmitter]: boolean } = {}
	local temporary = Temporary.readScope(if #roots > 2000 then workspace else nil)

	for _, root in roots do
		local reason = eligibleRoot(root, temporary)
		if reason then
			table.insert(exclusions, { root = root, reason = reason })
		else
			table.insert(areas, root)
			areaMembership[root] = true

			if root:IsA("ParticleEmitter") then
				table.insert(leaves, root)
				leafMembership[root] = true
			end
		end
	end

	if #leaves == #areas then
		-- Explorer already supplied the leaves. They were validated together
		-- above, with no yield that could invalidate the roster.
		publish(self, {
			generation = self.generation,
			roots = table.freeze(roots),
			areas = table.freeze(areas),
			exclusions = table.freeze(exclusions),
			members = table.freeze(leaves),
			membership = table.freeze(leafMembership),
			nodes = #areas,
			chunks = 1,
			maxChunkSeconds = os.clock() - started,
		}, areaMembership, completed)

		return previous + 1
	end

	local queue = table.create(#areas)

	for index, root in areas do
		queue[index] = { object = root, descend = not root:IsA("ParticleEmitter") }
	end

	local work: Work = {
		generation = self.generation,
		roots = roots,
		areas = areas,
		areaMembership = areaMembership,
		exclusions = exclusions,
		queue = queue,
		head = 1,
		tail = #queue,
		walked = {},
		found = {},
		members = {},
		nodes = 0,
		chunks = 0,
		maxChunkSeconds = 0,
		completed = completed,
	}

	self.work = work
	step(self, work)
	return work.generation
end

function Resolver.current(self: Resolver, result: Result): boolean
	return not self.closed and self.last == result and self.generation == result.generation
end

function Resolver.stats(
	self: Resolver
): { pending: boolean, scheduled: number, queued: number, generation: number }
	local work = self.work

	return {
		pending = work ~= nil,
		scheduled = if self.scheduled then 1 else 0,
		queued = if work then math.max(0, work.tail - work.head + 1) else 0,
		generation = self.generation,
	}
end

function Resolver.close(self: Resolver)
	self.closed = true
	self:cancel()
end

return Resolver
