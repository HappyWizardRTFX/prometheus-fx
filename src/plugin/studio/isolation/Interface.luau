--!strict
-- What Isolation.new returns.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Marker = require(script.Parent.Parent.IsolationMarker)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(solo: Context.Context)
	local root = solo.root
	local connections = solo.connections
	local watchers = solo.watchers
	local active = solo.active
	local restore = solo.restore
	local enroll = solo.enroll

	return {
		explorerNames = function(): boolean
			return solo.state.explorerNames
		end,

		setExplorerNames = function(enabled: boolean): (boolean, string)
			if solo.closed then
				return false, "Emitter isolation is closed."
			end

			if solo.state.explorerNames == enabled then
				return true, ""
			end

			if not active() then
				solo.state.explorerNames = enabled
				return true, ""
			end

			return solo.transact("Show Solo in Explorer", function()
				solo.state.explorerNames = enabled
			end)
		end,

		enroll = enroll,

		includeCreated = function(emitter: ParticleEmitter, recordingName: string): () -> ()
			return enroll(emitter, recordingName, true)
		end,

		toggle = solo.toggle,
		soloOne = solo.soloOne,
		soloAll = solo.soloAll,

		soloed = function(emitter: Instance): boolean
			return emitter.Parent ~= nil
				and emitter:IsDescendantOf(root)
				and solo.isSoloed(emitter :: ParticleEmitter)
		end,

		restore = restore,
		active = active,

		allows = function(emitter: ParticleEmitter): boolean
			if solo.earlier and solo.state.saved[emitter] then
				local rec = Marker.read(emitter)
				if rec then
					return rec.expectedEnabled
				end
			end

			local value = solo.desired(emitter)
			return value == nil or value
		end,

		issueInfo = function()
			return solo.recoveryIssue, solo.issues, solo.earlier
		end,

		playingCount = function(): number
			local count = 0

			if solo.state.global then
				for emitter in solo.state.global do
					if emitter:IsDescendantOf(root) then
						count += 1
					end
				end
			else
				for _, mask in solo.state.groups do
					for emitter in mask do
						if emitter:IsDescendantOf(root) then
							count += 1
						end
					end
				end
			end

			return count
		end,

		mutedInfo = function()
			return if active() then solo.cachedCount else 0, solo.cachedNames
		end,

		feedback = function(): string
			return solo.notice
		end,

		summary = function(): string
			if not active() then
				return if solo.notice ~= "" then solo.notice else solo.message
			end

			if not solo.summaryDirty then
				return solo.cachedSummary
			end

			local names: { string } = {}

			for emitter in solo.state.saved do
				local rec = Marker.read(emitter)
				if rec and not rec.expectedEnabled and emitter:IsDescendantOf(root) then
					table.insert(names, emitter.Name)
				end
			end

			table.sort(names)
			solo.cachedCount = #names

			solo.cachedNames = table.concat(names, ", ", 1, math.min(5, #names))
				.. (if #names > 5 then " and " .. (#names - 5) .. " more" else "")

			solo.cachedSummary = "Solo: "
				.. solo.cachedCount
				.. (if solo.cachedCount == 1 then " emitter muted" else " emitters muted")
				.. " · Restore before saving or Play"

			if solo.notice ~= "" and not solo.earlier then
				solo.cachedSummary = solo.notice
			end

			if solo.earlier then
				solo.cachedSummary = "Solo from an earlier session: "
					.. solo.cachedCount
					.. " emitter(s) muted"
			end

			if solo.recoveryIssue ~= "" then
				solo.cachedSummary = solo.recoveryIssue
			end

			if solo.message ~= "" then
				solo.cachedSummary ..= " " .. solo.message
			end

			if solo.notice ~= "" and (solo.earlier or solo.recoveryIssue ~= "") then
				solo.cachedSummary ..= " " .. solo.notice
			end

			solo.summaryDirty = false
			return solo.cachedSummary
		end,

		state = function()
			return Helpers.copy(solo.state)
		end,

		connectedCount = function(): number
			local count = 0

			for _, link in connections do
				if link.Connected then
					count += 1
				end
			end

			for _, links in watchers do
				for _, link in links do
					if link.Connected then
						count += 1
					end
				end
			end

			return count
		end,

		close = function(unloading: boolean?): (boolean, string)
			if solo.closed then
				return true, ""
			end

			local protected, ok, err = pcall(restore)
			if not protected then
				err, ok = ErrorText.clean(ok), false
			end

			if
				not unloading
				and not ok
				and (
					solo.state.global ~= nil
					or next(solo.state.groups) ~= nil
					or next(solo.state.saved) ~= nil
					or solo.pending ~= nil
				)
			then
				return false, err
			end

			solo.closed = true
			table.clear(solo.additions)
			table.clear(solo.additionRecordings)
			table.clear(solo.pendingReleases)
			table.clear(solo.pendingMarkers)

			for _, connection in connections do
				connection:Disconnect()
			end

			for _, links in watchers do
				for _, link in links do
					link:Disconnect()
				end
			end

			table.clear(watchers)
			table.clear(solo.records)
			table.clear(solo.recordOrder)

			return true, ""
		end,
	}
end

return Interface
