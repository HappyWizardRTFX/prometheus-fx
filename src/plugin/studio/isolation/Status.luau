--!strict
-- Tells the panel that something changed.
local Marker = require(script.Parent.Parent.IsolationMarker)
local Context = require(script.Parent.Context)

local Status = {}

-- Creates the functions that report a change.
function Status.create(solo: Context.Context)
	local changed = solo.changed

	local function endMutation()
		solo.mutating = false

		if next(solo.pendingMarkers) then
			local observed = solo.pendingMarkers
			solo.pendingMarkers = {}

			for _, refresh in observed do
				refresh()
			end
		end

		solo.queueReleases()
	end
	solo.endMutation = endMutation

	local function releaseCurrent(emitter: ParticleEmitter, release: Context.PendingRelease): boolean
		return solo.state.saved[emitter] == release.saved
			and emitter:IsDescendantOf(solo.root)
			and emitter:GetAttribute(Marker.attribute) == release.marker
			and emitter:GetAttribute(Marker.legacy) == release.legacy
	end
	solo.releaseCurrent = releaseCurrent

	local function notify()
		solo.summaryDirty = true

		if changed and not solo.closed then
			changed(
				solo.state.global ~= nil
					or next(solo.state.groups) ~= nil
					or next(solo.state.saved) ~= nil
					or solo.recoveryIssue ~= ""
			)
		end
	end
	solo.notify = notify

	local function active(): boolean
		return solo.state.global ~= nil
			or next(solo.state.groups) ~= nil
			or next(solo.state.saved) ~= nil
			or solo.recoveryIssue ~= ""
	end
	solo.active = active

	local function statusChanged()
		solo.summaryDirty = true

		if solo.statusQueued then
			return
		end

		solo.statusQueued = true
		task.defer(function()
			solo.statusQueued = false

			if not solo.closed then
				notify()
			end
		end)
	end
	solo.statusChanged = statusChanged
end

return Status
