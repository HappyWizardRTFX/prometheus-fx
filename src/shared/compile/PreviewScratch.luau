--!strict
-- Private numeric workspace. Returned artifacts never retain these mutable points.
local Types = require(script.Parent.Parent.Types)

local Scratch = {}

export type Entry = { index: number, version: number, error: number }

export type Workspace = {
	before: { number },
	after: { number },
	versions: { number },
	active: { boolean },
	heap: { Entry },
	free: { Entry },
	entries: { Entry },
	points: { Types.NativePoint },
	samples: { Types.NativePoint },
	entryUsed: number,
	pointUsed: number,
}

function Scratch.new(): Workspace
	return {
		before = {},
		after = {},
		versions = {},
		active = {},
		heap = {},
		free = {},
		entries = {},
		points = {},
		samples = {},
		entryUsed = 0,
		pointUsed = 0,
	}
end

function Scratch.begin(workspace: Workspace)
	table.clear(workspace.before)
	table.clear(workspace.after)
	table.clear(workspace.versions)
	table.clear(workspace.active)
	table.clear(workspace.heap)
	table.clear(workspace.free)
	table.clear(workspace.samples)

	workspace.entryUsed, workspace.pointUsed = 0, 0
end

function Scratch.point(workspace: Workspace): Types.NativePoint
	workspace.pointUsed += 1
	local point = workspace.points[workspace.pointUsed]
	if not point then
		point = { t = 0, value = 0, envelope = 0 }
		workspace.points[workspace.pointUsed] = point
	end

	return point
end

function Scratch.entry(workspace: Workspace): Entry
	workspace.entryUsed += 1
	local entry = workspace.entries[workspace.entryUsed]
	if not entry then
		entry = { index = 0, version = 0, error = 0 }
		workspace.entries[workspace.entryUsed] = entry
	end

	return entry
end

function Scratch.finish(workspace: Workspace)
	for i = #workspace.points, workspace.pointUsed + 1, -1 do
		workspace.points[i] = nil
	end

	for i = #workspace.entries, workspace.entryUsed + 1, -1 do
		workspace.entries[i] = nil
	end
end

function Scratch.clear(workspace: Workspace)
	Scratch.begin(workspace)
	table.clear(workspace.points)
	table.clear(workspace.entries)
end

function Scratch.stats(workspace: Workspace)
	return {
		pointSlots = #workspace.points,
		entrySlots = #workspace.entries,
		samples = #workspace.samples,
		boundary = "Counts of retained internal Lua records; not total engine/GPU memory or gross allocation.",
	}
end

return Scratch
