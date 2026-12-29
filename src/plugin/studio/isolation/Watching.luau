--!strict
-- Notices when somebody else changes a muted emitter.
local Http = game:GetService("HttpService")
local Marker = require(script.Parent.Parent.IsolationMarker)
local Context = require(script.Parent.Context)

local Watching = {}

local function malformedMarker(wire: any): boolean
	if type(wire) ~= "string" then
		return true
	end

	local ok, record = pcall(Http.JSONDecode, Http, wire)

	-- Keep records that can still carry ownership or belong to an unsupported version.
	return not (ok and type(record) == "table" and (record.v ~= nil or record.owner ~= nil))
		and not wire:find("· user ", 1, true)
end

-- Creates watchState.
function Watching.create(solo: Context.Context)
	local root = solo.root
	local watchers = solo.watchers
	local pendingReleases = solo.pendingReleases
	local statusChanged = solo.statusChanged

	local function watchState()
		for emitter, link in watchers do
			if not solo.state.saved[emitter] then
				for _, sub in link do
					sub:Disconnect()
				end

				watchers[emitter] = nil
			end
		end

		for emitter in solo.state.saved do
			if watchers[emitter] then
				continue
			end

			local function observed()
				local saved = solo.state.saved[emitter]
				if
					not saved
					or solo.closed
					or solo.mutating
					or (
						emitter.Enabled == saved.expectedEnabled
						and emitter.Name == saved.expectedName
						and emitter:IsDescendantOf(root)
					)
				then
					return
				end

				if emitter.Name ~= saved.expectedName or not emitter:IsDescendantOf(root) then
					solo.notice = "Solo preserved an external change to " .. emitter.Name .. "."
				end

				statusChanged()
			end

			local function tagChanged()
				if solo.closed or not solo.state.saved[emitter] then
					return
				end

				if solo.mutating then
					solo.pendingMarkers[emitter] = tagChanged
					return
				end

				local record = Marker.read(emitter)
				if record then
					pendingReleases[emitter] = nil

					if record.owner ~= solo.owner then
						solo.recoveryIssue = "Solo belongs to another Studio user."
						statusChanged()
					else
						solo.state.saved[emitter].enabled = record.enabled
					end

					return
				end

				local primary = emitter:GetAttribute(Marker.attribute)
				local legacy = emitter:GetAttribute(Marker.legacy)
				local raw = if primary ~= nil then primary else legacy
				if (primary ~= nil and legacy ~= nil) or not malformedMarker(raw) then
					pendingReleases[emitter] = nil
					return
				end

				pendingReleases[emitter] =
					{ saved = solo.state.saved[emitter], marker = primary, legacy = legacy }
				solo.queueReleases()
			end

			watchers[emitter] = {
				emitter.Changed:Connect(function(property)
					if property == "Enabled" or property == "Name" or property == "Parent" then
						observed()
					end
				end),
				emitter:GetAttributeChangedSignal(Marker.attribute):Connect(tagChanged),
				emitter:GetAttributeChangedSignal(Marker.legacy):Connect(tagChanged),
			}
		end
	end
	solo.watchState = watchState
end

return Watching
