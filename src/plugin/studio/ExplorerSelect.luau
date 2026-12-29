--!strict
local Targets = require(script.Parent.EffectTargets)

local Selector = {}
Selector.__index = Selector

export type Snapshot = {
	mode: "All" | "Effect" | "Parent" | "Recall",
	roots: { Instance },
	members: { ParticleEmitter },
	membership: { [ParticleEmitter]: boolean },
	selection: { Instance }?,
}

export type Controller = typeof(setmetatable(
	{} :: {
		boundary: Instance,
		origins: () -> { Instance },
		setSelection: ({ Instance }) -> number?,
		readSelection: (() -> { Instance })?,
		returnSelection: (() -> { Instance }?)?,
		recallSingle: (() -> { Instance }?)?,
		closed: boolean,
		metrics: {
			captures: number,
			applied: number,
			queryMs: number,
			setMs: number,
			synchronousHandlingMs: number,
			ownMs: number,
		},
	},
	Selector
))

function Selector.new(
	boundary: Instance,
	origins: () -> { Instance },
	setSelection: ({ Instance }) -> number?,
	readSelection: (() -> { Instance })?,
	returnSelection: (() -> { Instance }?)?,
	recallSingle: (() -> { Instance }?)?
): Controller
	return setmetatable({
		boundary = boundary,
		origins = origins,
		setSelection = setSelection,
		readSelection = readSelection,
		returnSelection = returnSelection,
		recallSingle = recallSingle,
		closed = false,
		metrics = { captures = 0, applied = 0, queryMs = 0, setMs = 0, synchronousHandlingMs = 0, ownMs = 0 },
	}, Selector)
end

function Selector.capture(self: Controller, mode: string): Snapshot?
	if self.closed or (mode ~= "All" and mode ~= "Effect" and mode ~= "Parent" and mode ~= "Recall") then
		return nil
	end

	local started = os.clock()
	local selection = if mode == "Recall"
		then (if self.recallSingle then self.recallSingle() or {} else {})
		else if mode == "Parent" and self.returnSelection then self.returnSelection() else nil

	local targets = if selection
		then { roots = selection, members = {}, membership = {} }
		else Targets.collect(mode, if mode == "All" then {} else self.origins(), self.boundary)

	local elapsed = (os.clock() - started) * 1000
	self.metrics.captures += 1
	self.metrics.queryMs += elapsed
	self.metrics.ownMs += elapsed

	return {
		mode = mode,
		roots = targets.roots,
		members = targets.members,
		membership = targets.membership,
		selection = selection,
	}
end

local function sameRoots(a: { Instance }, b: { Instance }): boolean
	if #a ~= #b then
		return false
	end

	local seen: { [Instance]: boolean } = {}

	for _, root in a do
		seen[root] = true
	end

	for _, root in b do
		if not seen[root] then
			return false
		end
	end

	return true
end

function Selector.already(self: Controller, snapshot: Snapshot): boolean
	local read = self.readSelection
	if not read then
		return false
	end

	local selected = read()

	if snapshot.selection then
		return sameRoots(selected, snapshot.selection)
	end

	if #selected ~= #snapshot.members then
		return false
	end

	for _, object in selected do
		if not snapshot.membership[object :: ParticleEmitter] then
			return false
		end
	end

	return true
end

local function summary(snapshot: Snapshot, already: boolean): string
	if snapshot.selection then
		local selected = snapshot.selection
		if #selected == 1 then
			return if already
				then "Already selected: " .. selected[1].Name
				else "Selected " .. selected[1].Name
		end

		for _, object in selected do
			if not object:IsA("ParticleEmitter") then
				return if already
					then "Already selected: last emitter group"
					else "Selected last emitter group"
			end
		end

		return (if already then "Already selected: " else "Selected ") .. #selected .. " emitters"
	end

	local count = #snapshot.members
	if count == 1 then
		return (if already then "Already selected: " else "Selected ") .. snapshot.members[1].Name
	end

	if snapshot.mode == "All" then
		return if already
			then "Already selected: all " .. count .. " emitters in the place"
			else "Selected " .. count .. " emitters in the place"
	end

	return if already
		then "Already selected: these " .. count .. " emitters"
		else "Selected " .. count .. " emitters in " .. (if #snapshot.roots == 1
			then snapshot.roots[1].Name
			else "these objects")
end

function Selector.apply(self: Controller, snapshot: Snapshot): (boolean, Snapshot?, string, boolean?)
	if self.closed then
		return false, nil, "The selection command is closed."
	end

	local started = os.clock()
	local fresh: Snapshot? = nil
	local unchanged = false

	if snapshot.mode == "All" and not snapshot.selection then
		-- Validate the entire live scope against the shown roster. When it
		-- matches, there is no second array or membership table to retain.
		unchanged = Targets.sameAll(snapshot, self.boundary)
		local elapsed = (os.clock() - started) * 1000
		self.metrics.queryMs += elapsed
		self.metrics.ownMs += elapsed
		started = os.clock()
	else
		fresh = self:capture(snapshot.mode)
		if not fresh then
			return false, nil, "The selection scope is unavailable."
		end

		started = os.clock()
		unchanged = (snapshot.selection ~= nil) == (fresh.selection ~= nil)
			and sameRoots(snapshot.roots, fresh.roots)
			and #snapshot.members == #fresh.members
		if unchanged then
			for _, emitter in snapshot.members do
				if not fresh.membership[emitter] then
					unchanged = false
					break
				end
			end
		end
	end

	if not unchanged then
		self.metrics.ownMs += (os.clock() - started) * 1000
		return false,
			fresh or self:capture(snapshot.mode),
			"Selection scope changed. Review the refreshed count."
	end

	if #(snapshot.selection or snapshot.members) == 0 then
		local message = if snapshot.selection
			then "Select an emitter or group first."
			else "There are no emitters in this scope."

		return false, nil, message
	end

	if self:already(snapshot) then
		return true, nil, summary(snapshot, true), false
	end

	local selected: { Instance }

	if snapshot.selection then
		selected = snapshot.selection
	else
		selected = table.clone(snapshot.members) :: any
	end

	self.metrics.ownMs += (os.clock() - started) * 1000
	local setStart = os.clock()
	local synchronousHandlingMs = self.setSelection(selected)

	self.metrics.setMs += (os.clock() - setStart) * 1000
	self.metrics.synchronousHandlingMs += synchronousHandlingMs or 0
	if self.readSelection and not self:already(snapshot) then
		return false, nil, "Studio did not confirm the new selection.", false
	end

	self.metrics.applied += 1
	return true, nil, summary(snapshot, false), true
end

function Selector.close(self: Controller)
	self.closed = true
end

return Selector
