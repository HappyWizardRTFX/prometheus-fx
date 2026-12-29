--!strict
-- UX pass G1/G2: a group preset keeps a small structure (Model / Part /
-- Attachment containers) plus up to 16 emitter snapshots. Attachment CFrames
-- stay relative to their Part; Part CFrames are relative to the group root.
-- Scripts and other classes are skipped; a Folder on the way is flattened.
local Snapshot = require(script.Parent.EmitterPresetSnapshot)
local Safe = require(script.Parent.SafePayload)
local Marker = require(script.Parent.IsolationMarker)
local Temporary = require(script.Parent.TemporaryPreview)
local Schema = require(script.Parent.Parent.Runtime.Schema)

local Group = { limit = 16, maximumNodes = 64, maximumDepth = 8 }

export type Node = {
	class: string,
	name: string,
	cframe: { number }?,
	size: { number }?,
	emitter: number?,
	children: { Node },
}

export type Data = { kind: string, version: number, root: Node, emitters: { Snapshot.Data } }

local containers = { Model = true, Part = true, Attachment = true }
local groupFields = { kind = true, version = true, root = true, emitters = true }
local nodeFields = { class = true, name = true, cframe = true, size = true, emitter = true, children = true }

local function classOf(instance: Instance): string?
	if instance:IsA("ParticleEmitter") then
		return "Emitter"
	elseif instance:IsA("Attachment") then
		return "Attachment"
	elseif Schema.isPartContainer(instance) then
		return "Part"
	elseif instance:IsA("Model") then
		return "Model"
	end

	return nil
end

local function packFrame(frame: CFrame): { number }
	local values = { frame:GetComponents() }
	for index, value in values do
		-- Store at float32-safe precision so a round trip compares equal.
		values[index] = math.round(value * 1e5) / 1e5
	end

	return values
end

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function Group.frame(values: { number }): CFrame
	return CFrame.new(table.unpack(values))
end

local function emitters(root: Instance): { ParticleEmitter }
	local found: { ParticleEmitter } = {}

	for _, item in root:GetDescendants() do
		if item:IsA("ParticleEmitter") and not Temporary.is(item) then
			table.insert(found, item)
		end
	end

	return found
end

-- The selection is a group source when it is one Part / Attachment / Model
-- holding emitters, or two or more emitters. Otherwise the normal one-emitter
-- save applies. A nil root with emitters means "no shared container".
function Group.source(selection: { Instance }): (boolean, Instance?, { ParticleEmitter }, string?)
	if #selection == 1 then
		local item = selection[1]
		local class = classOf(item)
		if not class or class == "Emitter" or Temporary.is(item) or not item:IsDescendantOf(game) then
			return false, nil, {}, nil
		end

		local list = emitters(item)
		if #list == 0 then
			return false, nil, {}, nil
		end

		if #list > Group.limit then
			return true, item, list, "Group presets hold at most 16 emitters."
		end

		return true, item, list, nil
	end

	if #selection < 2 then
		return false, nil, {}, nil
	end

	local list: { ParticleEmitter } = {}

	for _, item in selection do
		if not item:IsA("ParticleEmitter") or Temporary.is(item) or not item:IsDescendantOf(game) then
			return false, nil, {}, nil
		end

		table.insert(list, item)
	end

	if #list > Group.limit then
		return true, nil, list, "Group presets hold at most 16 emitters."
	end

	-- Nearest container that holds every selected emitter.
	local candidate = list[1].Parent
	while candidate and candidate ~= workspace and candidate ~= game do
		local class = classOf(candidate)
		if class and containers[class] then
			local all = true

			for _, item in list do
				if not item:IsDescendantOf(candidate) then
					all = false
					break
				end
			end

			if all then
				return true, candidate, list, nil
			end
		end

		candidate = candidate.Parent
	end

	return true, nil, list, nil
end

function Group.capture(root: Instance?, list: { ParticleEmitter }, reader: Snapshot.Reader?): (Data?, string?)
	if #list == 0 or #list > Group.limit then
		return nil, "Group presets hold 1 to 16 emitters."
	end

	local included: { [Instance]: boolean } = {}

	for _, item in list do
		included[item] = true
	end

	local snapshots: { Snapshot.Data } = {}
	local problem: string? = nil

	local reference = if root and root:IsA("Attachment")
		then root.WorldCFrame
		elseif root then (root :: PVInstance):GetPivot()
		else CFrame.identity

	local function emitterNode(item: ParticleEmitter): Node?
		local data, invalid = Snapshot.capture(item, reader)
		if not data then
			problem = invalid or ("Could not capture " .. item.Name)
			return nil
		end

		table.insert(snapshots, data)
		return { class = "Emitter", name = Marker.authoredName(item), emitter = #snapshots, children = {} }
	end

	local function build(item: Instance): { Node }
		local class = classOf(item)
		if class == "Emitter" then
			local node = if included[item] then emitterNode(item :: ParticleEmitter) else nil
			return if node then { node } else {}
		end

		local children: { Node } = {}

		for _, child in item:GetChildren() do
			for _, node in build(child) do
				table.insert(children, node)
			end
		end

		if #children == 0 or not class then
			-- Unknown classes (Folder, scripts...) are flattened or skipped.
			return children
		end

		local node: Node = { class = class, name = item.Name, children = children }

		if class == "Attachment" then
			local attachment = item :: Attachment
			local part = if item == root then attachment:FindFirstAncestorWhichIsA("BasePart") else nil

			-- A selected nested root loses its outer attachments when recreated on a new Part.
			node.cframe = packFrame(
				if part
						and Schema.isPartContainer(part)
						and attachment.Parent ~= part
					then (part :: BasePart).CFrame:ToObjectSpace(attachment.WorldCFrame)
					else attachment.CFrame
			)
		elseif class == "Part" then
			local part = item :: BasePart
			node.cframe = packFrame(reference:ToObjectSpace(part.CFrame))
			node.size = { part.Size.X, part.Size.Y, part.Size.Z }
		end

		return { node }
	end

	local rootNode: Node

	if root then
		local nodes = build(root)
		if #nodes ~= 1 or problem then
			return nil, problem or "The selected container holds no emitters."
		end

		rootNode = nodes[1]
	else
		rootNode = { class = "Group", name = "Group", children = {} }
		local carriers: { [ParticleEmitter]: BasePart } = {}
		local selectedCarriers: { [BasePart]: boolean } = {}

		for _, item in list do
			local carrier = item:FindFirstAncestorWhichIsA("BasePart")
			if carrier and Schema.isPartContainer(carrier) then
				local part = carrier :: BasePart
				carriers[item], selectedCarriers[part] = part, true
			end
		end

		local seen: { [BasePart]: boolean } = {}

		for _, item in list do
			local carrier = carriers[item]
			if carrier then
				-- A selected outer carrier already holds the inner structure.
				-- Start from it even when Explorer lists the nested emitter first.
				for ancestor in selectedCarriers do
					if carrier:IsDescendantOf(ancestor) then
						carrier = ancestor
					end
				end

				if not seen[carrier] then
					if #rootNode.children == 0 then
						reference = carrier.CFrame
					end

					seen[carrier] = true

					for _, node in build(carrier) do
						table.insert(rootNode.children, node)
					end
				end
			else
				local node = emitterNode(item)
				if not node then
					return nil, problem
				end

				table.insert(rootNode.children, node)
			end
		end

		if next(seen) then
			rootNode.class = "Model"
			for _, node in rootNode.children do
				if node.class ~= "Part" then
					return nil, "Select emitters with a Part carrier for each group member."
				end
			end
		end
	end

	if problem then
		return nil, problem
	end

	if #snapshots ~= #list then
		return nil, "Some selected emitters are outside the group container."
	end

	local data: Data = { kind = "group", version = 1, root = rootNode, emitters = snapshots }
	return Group.validate(data)
end

function Group.validate(raw: any): (Data?, string?)
	local bad = "Unsupported group preset. Original preserved."

	if
		not Safe.fields(raw, groupFields)
		or raw.kind ~= "group"
		or raw.version ~= 1
		or not Safe.array(raw.emitters, Group.limit)
		or #raw.emitters < 1
	then
		return nil, bad
	end

	for _, data in raw.emitters do
		local valid, problem = Snapshot.validate(data)
		if not valid then
			return nil, problem or bad
		end
	end

	local used: { [number]: boolean } = {}
	local nodes = 0
	local function check(node: any, depth: number, top: boolean): boolean
		nodes += 1
		if
			not Safe.fields(node, nodeFields)
			or nodes > Group.maximumNodes
			or depth > Group.maximumDepth
			or type(node.name) ~= "string"
			or #node.name > 100
			or not utf8.len(node.name)
			or not Safe.array(node.children, Group.maximumNodes)
		then
			return false
		end

		local class = node.class
		if class == "Group" then
			if not top then
				return false
			end
		elseif class == "Emitter" then
			local index = node.emitter
			if
				type(index) ~= "number"
				or index % 1 ~= 0
				or not raw.emitters[index]
				or used[index]
				or #node.children ~= 0
			then
				return false
			end

			used[index] = true
		elseif not containers[class] then
			return false
		end

		if node.cframe ~= nil then
			if not Safe.array(node.cframe, 12) or #node.cframe ~= 12 then
				return false
			end

			for _, value in node.cframe do
				if not finite(value) then
					return false
				end
			end
		end

		if (class == "Attachment" or class == "Part") and node.cframe == nil then
			return false
		end

		if class == "Part" then
			local size = node.size
			if not Safe.array(size, 3) or #size ~= 3 then
				return false
			end

			for _, value in size do
				if not finite(value) or value <= 0 then
					return false
				end
			end
		end

		for _, child in node.children do
			if not check(child, depth + 1, false) then
				return false
			end
		end

		return true
	end

	if not check(raw.root, 1, true) then
		return nil, bad
	end

	for index in raw.emitters do
		if not used[index] then
			return nil, bad
		end
	end

	return raw :: Data, nil
end

function Group.count(data: Data): number
	return #data.emitters
end

-- Which creation types a group can use, with the reason when it cannot.
function Group.supports(data: Data, kind: string): (boolean, string?)
	if kind == "Emitter" then
		return false, "Group presets create a Part or an Attachment. Choose another type."
	end

	if kind == "AttachmentEmitter" and data.root.class == "Model" then
		return false, "This group holds a Model. Create it with Part + Attachment."
	end

	return true, nil
end

local function effectPart(name: string, frame: CFrame, size: Vector3): Part
	local part = Instance.new("Part")
	part.Name, part.Size, part.CFrame = name, size, frame
	part.Anchored, part.Transparency, part.CastShadow = true, 1, false
	part.CanCollide, part.CanTouch, part.CanQuery = false, false, false
	part.AudioCanCollide, part.EnableFluidForces, part.Massless = false, false, true

	return part
end

-- Builds the unparented structure. `prepared` are the materialized emitters in
-- data.emitters order; `created` collects every new container for cleanup.
-- Returns the roots to parent under `destination` (one, except Part content
-- spread into an existing Part).
function Group.build(
	data: Data,
	kind: string,
	prepared: { ParticleEmitter },
	base: CFrame,
	created: { Instance },
	freshName: (string, Instance?) -> string
): { Instance }
	local function make(node: Node, parentFrame: CFrame): Instance?
		local instance: Instance
		local frame = parentFrame

		if node.class == "Emitter" then
			local emitter = prepared[node.emitter :: number]
			emitter.Name = node.name
			return emitter
		elseif node.class == "Part" then
			local size = node.size :: { number }
			local part = effectPart(
				node.name,
				base * Group.frame(node.cframe :: { number }),
				Vector3.new(size[1], size[2], size[3])
			)
			instance, frame = part, part.CFrame
		elseif node.class == "Attachment" then
			local attachment = Instance.new("Attachment")
			attachment.Name, attachment.CFrame = node.name, Group.frame(node.cframe :: { number })
			instance = attachment
		else
			local model = Instance.new("Model")
			model.Name = node.name
			instance = model
		end

		table.insert(created, instance)

		for _, child in node.children do
			local made = make(child, frame)
			if made then
				made.Parent = instance
			end
		end

		return instance
	end

	local root = data.root
	local roots: { Instance } = {}
	local wantsPart = kind == "Full" or kind == "PartEmitter"
	if root.class == "Group" or (root.class == "Attachment" and wantsPart) then
		-- No container of its own: wrap it like a normal new effect.
		local outer: Instance? = nil

		if wantsPart then
			local part = effectPart(freshName("P_VFX", nil), base, Vector3.new(3, 1, 3))
			table.insert(created, part)
			outer = part
		end

		if root.class == "Attachment" then
			local attachment = make(root, base) :: Instance
			attachment.Parent = outer
			table.insert(roots, outer :: Instance)

			return roots
		end

		local holder: Instance? = outer

		if kind == "Full" or kind == "AttachmentEmitter" then
			local attachment = Instance.new("Attachment")
			attachment.Name = freshName("A_VFX", outer)
			table.insert(created, attachment)
			attachment.Parent = outer
			holder = attachment

			if not outer then
				outer = attachment
			end
		end

		for _, child in root.children do
			local made = make(child, base)
			if made then
				made.Parent = holder
			end
		end

		table.insert(roots, outer :: Instance)
		return roots
	end

	if root.class == "Part" and kind == "AttachmentEmitter" then
		-- Part content goes into the selected Part.
		for _, child in root.children do
			local made = make(child, base)
			if made then
				table.insert(roots, made)
			end
		end

		return roots
	end

	local made = make(root, base)
	if made then
		table.insert(roots, made)
	end

	return roots
end

return Group
