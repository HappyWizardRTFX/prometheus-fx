--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local ActionHistory = require(script.Parent.ActionHistory)

-- Native history owns an index; settings reconciliation owns exact record
-- snapshots and layout deltas. The helper is excluded from saving.
local CHS = game:GetService("ChangeHistoryService")
local storage = game:GetService("ServerStorage")
local Library = require(script.Parent.ColorPresetStore)
local Layout = require(script.Parent.Parent.editor.PresetLayout)
local Read = require(script.Parent.SettingsRead)

local History = {}
local HISTORY_LIMIT = 256

type LocalRecord = (string, () -> boolean, () -> boolean) -> () -> boolean

type Channel = {
	recording: string,
	folder: string,
	subject: string?,
	record: LocalRecord?,
	shared: (() -> boolean)?,
	owner: any?,
}

function History.new(
	pluginInstance: Plugin,
	changed: (boolean, string?) -> (),
	layout: Layout.Port?,
	channel: Channel?
)
	local recordingName = if channel then channel.recording else "PrometheusFX.GradientDelete"
	local subject = (channel and channel.subject) or "Gradient"
	local changeSubject = if channel and channel.subject then subject else "a gradient"
	local root: Folder? = nil
	local index: IntValue? = nil
	local connection: RBXScriptConnection? = nil
	local historyConnections: { RBXScriptConnection } = {}
	local entries: { any } = {}
	local offset = 0
	local failedDelete: any = nil

	local localDelete: any = nil
	local closed, running, deleting = false, false, false
	local creationUndone = false

	local function applyLayout(entry: any, applied: boolean, allowClosed: boolean?): (boolean, string?)
		if not layout then
			return false, "Preset layout history is unavailable."
		end

		local first = entry.first
		entry.first = false
		local current, problem

		if layout.refresh then
			current, problem = layout.refresh()
		else
			current = layout.read()
		end

		if not current then
			return false, problem
		end

		if closed and not allowClosed then
			return false, subject .. " history is closed."
		end

		if first and applied then
			if not Read.equal(current, entry.before) then
				entry.noWriteReason =
					"Shelf change was not applied: layout changed during the gesture. No settings were written."

				return false, entry.noWriteReason
			end

			return layout.write(current, entry.after)
		end

		local before, after =
			if applied then entry.before else entry.after, if applied then entry.after else entry.before
		local desired, failure = Layout.delta(current, before, after, entry.ranks)
		if not desired then
			return false, failure
		end

		return layout.write(current, desired)
	end

	local function applyEntry(entry: any, applied: boolean, allowClosed: boolean?): (boolean, string?)
		if entry.noWriteReason then
			return true, entry.noWriteReason
		end

		if entry.kind == "Setting" then
			return entry.apply(applied)
		end

		if entry.kind == "Layout" then
			local effective = applied and not entry.recovering

			if not applied then
				entry.recovering = false
			end

			return applyLayout(entry, effective, allowClosed)
		end

		if entry.kind == "Hide" then
			if not layout or not layout.setHidden then
				return false, "Preset visibility history is unavailable."
			end

			return layout.setHidden(entry.id, if applied then entry.after else entry.before)
		end

		if applied and not entry.recovering then
			return Library.remove(pluginInstance, entry.snapshot.record.id, entry.snapshot.record)
		end

		return Library.restore(pluginInstance, entry.snapshot)
	end

	local function attached(): boolean
		return root ~= nil and root.Parent == storage and index ~= nil and index.Parent == root
	end

	local function position(): number
		return if not index or not attached() then 0 else index.Value
	end

	local function dispose()
		if connection then
			connection:Disconnect()
			connection = nil
		end

		if root then
			root:Destroy()
			root = nil
		end

		index = nil
		creationUndone = false
	end

	local function finishSettings()
		deleting = false

		if closed then
			dispose()
		end
	end

	local function undoSettings(apply: () -> (boolean, string?)): (boolean, string?)
		deleting = true
		local called, ok, reason = pcall(apply)
		finishSettings()

		return called and ok == true, if called then reason else ErrorText.clean(ok)
	end

	local function ownsReplay(): boolean
		return attached() or creationUndone
	end

	local function reconcile()
		if running or closed or deleting or not ownsReplay() then
			return
		end

		local current = position()
		local changedPosition = false

		for i, entry in entries do
			if (current >= i + offset) ~= entry.applied then
				changedPosition = true
				break
			end
		end

		if not changedPosition then
			return
		end

		running = true
		task.defer(function()
			local again = true
			while again and not closed and index and ownsReplay() do
				again = false

				-- Reverse deletion order restores the original library positions.
				for _, restore in { true, false } do
					for n = 1, #entries do
						if closed or not ownsReplay() then
							break
						end

						local i = if restore then #entries + 1 - n else n
						local entry = entries[i]
						local desired = position() >= i + offset
						if desired == entry.applied or desired == restore then
							continue
						end

						local invoked, ok, problem = pcall(applyEntry, entry, desired)
						if not invoked then
							problem, ok = ErrorText.clean(ok), false
						end

						-- A failed readback may follow a successful settings write.
						-- Unknown state must be reconciled on the next Undo/Redo.
						entry.applied = if ok then desired else nil

						if not closed then
							changed(ok and not entry.noWriteReason, entry.noWriteReason or problem)
						end

						again = again or (ok and (position() >= i + offset) ~= desired)
					end
				end
			end

			running = false

			if closed then
				dispose()
			end
		end)
	end

	local function historyChanged(name: string, undo: boolean)
		if name == recordingName and root and not closed then
			-- The first Undo detaches the marker and retains Value=1. Redo
			-- revokes that permission even if native attachment is still pending.
			creationUndone = undo and not attached()
			reconcile()
		end
	end

	local function record(entry: any, label: string): (boolean, string?)
		if closed then
			return false, subject .. " history is closed."
		end

		if running or deleting then
			return false, "Undo is still being applied; try again."
		end

		if CHS:IsRecordingInProgress() then
			return false, "Finish the current edit before changing " .. changeSubject .. "."
		end

		local shared = if channel and channel.shared
			then channel.shared()
			else game:FindService("NetworkClient") ~= nil

		local localHistory: LocalRecord? = nil

		if shared then
			if channel and channel.record then
				localHistory = channel.record
			elseif layout then
				localHistory = layout.record
			end

			if not localHistory then
				return false, "Personal settings history is unavailable in this shared place."
			end
		end

		if entry.kind == "Layout" then
			if not layout then
				return false, "Preset layout history is unavailable."
			end

			local current, problem

			if layout.refresh then
				current, problem = layout.refresh()
			else
				current = layout.read()
			end

			if not current then
				return false, problem
			end

			if not Read.equal(current, entry.before) then
				return false, "Preset layout changed during the gesture; original preserved."
			end

			if closed or running or deleting then
				return false, "Undo is still being applied; try again."
			end
		end

		if root and not attached() and not creationUndone then
			-- A user removed/moved the helper, rather than undoing our creation.
			-- Start a new journal from the current library; never write to a dead
			-- Instance or replay its old entries over current settings.
			dispose()
			table.clear(entries)
			offset = 0
		end

		for i, existing in entries do
			if index and (position() >= i + offset) ~= existing.applied then
				reconcile()
				return false, subject .. " Undo is still being applied"
			end
		end

		if root and not attached() then
			dispose()
			table.clear(entries)
			offset = 0
		end

		local beforePosition = position()
		deleting = true

		local function complete()
			finishSettings()

			if not closed then
				reconcile()
			end
		end

		-- Settings I/O can yield. Confirm it before opening or exposing a scene marker.
		local invoked, applied, failure = pcall(applyEntry, entry, true)
		if not invoked or not applied then
			if entry.kind == "Delete" then
				failedDelete = entry.snapshot
			end

			complete()
			return false, if invoked then failure else ErrorText.clean(applied)
		end

		if localHistory then
			if closed then
				pcall(applyEntry, entry, false, true)
				finishSettings()
				return false, subject .. " history is closed."
			end

			local function replay(redo: boolean): boolean
				if closed or running or deleting then
					return false
				end

				deleting = true
				local called, saved, issue = pcall(applyEntry, entry, redo)
				if called and saved and closed then
					pcall(applyEntry, entry, not redo, true)
				end

				finishSettings()

				if not closed then
					changed(called and saved, if called then issue else ErrorText.clean(saved))
				end

				return called and saved and not closed
			end

			entry.localUndo = localHistory(label, function()
				return replay(false)
			end, function()
				return replay(true)
			end)
			if entry.kind == "Delete" then
				localDelete = entry
			end

			complete()
			return true, nil
		end

		local token: string? = nil
		local nextIndex = math.max(beforePosition, offset) + 1
		local created = false
		local confirmed, problem = pcall(function()
			assert(
				not closed and position() == beforePosition and (not root or attached()),
				"Preset history changed during the save."
			)

			if root then
				root.Archivable = true
			end

			token = assert(CHS:TryBeginRecording(recordingName, label), "Studio history is busy.")

			if not root then
				local folder = Instance.new("Folder")
				root, created = folder, true
				folder.Name = if channel then channel.folder else "Prometheus FX Gradient Undo"
				folder.Parent = storage

				local marker = Instance.new("IntValue")
				index = marker
				marker.Name, marker.Parent = "HistoryIndex", folder
				connection = marker.Changed:Connect(function()
					if index == marker then
						reconcile()
					end
				end)

				if #historyConnections == 0 then
					table.insert(
						historyConnections,
						CHS.OnUndo:Connect(function(name)
							historyChanged(name, true)
						end)
					)

					table.insert(
						historyConnections,
						CHS.OnRedo:Connect(function(name)
							historyChanged(name, false)
						end)
					)
				end
			end

			assert(index, "Preset history marker is missing.").Value = nextIndex
			ActionHistory.finishRecording(
				token :: string,
				Enum.FinishRecordingOperation.Commit,
				recordingName,
				true,
				if channel then channel.owner else nil
			)

			token = nil
		end)

		local folder = root
		if folder then
			pcall(function()
				folder.Archivable = false
			end)
		end

		if not confirmed then
			if token then
				pcall(ActionHistory.finishRecording, token, Enum.FinishRecordingOperation.Cancel)
			end

			if created then
				dispose()
			end

			local reverted, restored = pcall(function(): boolean
				local restoredEntry = applyEntry(entry, false, true)
				return restoredEntry
			end)
			if (not reverted or not restored) and entry.kind == "Delete" then
				failedDelete = entry.snapshot
			end

			complete()
			return false, ErrorText.clean(problem)
		end

		local slot = nextIndex - offset
		for i = #entries, slot, -1 do
			entries[i] = nil
		end

		entry.applied = true
		entries[slot] = entry

		if #entries > HISTORY_LIMIT then
			table.remove(entries, 1)
			offset += 1
		end

		complete()
		return true, nil
	end

	return {
		prepareSetting = function(redo: boolean): (boolean, (() -> ())?)
			if closed or running or deleting then
				return false, nil
			end

			local entry = entries[position() + (if redo then 1 else 0) - offset]
			if not entry or entry.kind ~= "Setting" then
				return false, nil
			end

			if entry.applied == redo then
				return true, nil
			end

			deleting = true

			local invoked, ok = pcall(function(): boolean
				return (applyEntry(entry, redo))
			end)
			if invoked and ok and closed then
				pcall(applyEntry, entry, not redo, true)
			end

			finishSettings()

			if not invoked or not ok or closed then
				return false, nil
			end

			entry.applied = redo

			return true,
				function()
					entry.applied = if applyEntry(entry, not redo) then not redo else nil
				end
		end,

		changeSetting = function(label: string, apply: (boolean) -> (boolean, string?)): (boolean, string?)
			return record({ kind = "Setting", apply = apply }, label)
		end,

		changeLayout = function(
			before: Layout.Layout,
			after: Layout.Layout,
			label: string,
			ranks: { [string]: boolean }?
		): (boolean, string?, any?)
			local entry = {
				kind = "Layout",
				localUndo = nil :: (() -> boolean)?,
				noWriteReason = nil :: string?,
				before = Read.copy(before),
				after = Read.copy(after),
				ranks = ranks,
				first = true,
			}
			local ok, problem = record(entry, label)

			local owned = entry.localUndo ~= nil or table.find(entries, entry) ~= nil
			return ok, problem, if owned and not entry.noWriteReason then entry else nil
		end,

		undoLayout = function(entry: any): (boolean, string?)
			if entry.localUndo then
				local ok = entry.localUndo()
				return ok, if ok then nil else "Undo the latest edit first."
			end

			local number = table.find(entries, entry)
			if closed or running or deleting or not number or entry.kind ~= "Layout" then
				return false, subject .. " Undo is unavailable; try again."
			end

			entry.recovering = true

			return undoSettings(function()
				local ok, problem = applyLayout(entry, false)
				entry.applied = if ok then position() >= number + offset else nil
				return ok, problem
			end)
		end,

		undoDelete = function(snapshot: any): (boolean, string?)
			if closed or running or deleting then
				return false, subject .. " Undo is still being applied; try again."
			end

			if failedDelete == snapshot then
				return undoSettings(function()
					local ok, problem = Library.restore(pluginInstance, snapshot)
					if ok then
						failedDelete = nil
					end

					return ok, problem
				end)
			end

			if localDelete and localDelete.snapshot == snapshot then
				local ok = localDelete.localUndo()
				return ok, if ok then nil else "Undo the latest edit first."
			end

			local owned: any = nil
			local number = 0

			for i, entry in entries do
				if entry.kind == "Delete" and entry.snapshot == snapshot then
					owned, number = entry, i
				end
			end

			if not owned then
				return false, subject .. " Undo no longer belongs to this panel."
			end

			-- Once recovery is requested, neither an unconfirmed delete retry nor
			-- a later history notification may delete that recovery again.
			owned.recovering = true

			return undoSettings(function()
				local ok, problem = Library.restore(pluginInstance, snapshot)
				owned.applied = if ok then position() >= number + offset else nil
				return ok, problem
			end)
		end,

		remove = function(id: string, expected: any?): (boolean, string?, any?)
			local snapshot, problem = Library.snapshot(pluginInstance, id, expected)
			if not snapshot then
				return false, problem, nil
			end

			local entry = { kind = "Delete", snapshot = snapshot, localUndo = nil :: (() -> boolean)? }
			local ok, failure = record(entry, "PFX: Delete gradient")

			return ok,
				failure,
				if entry.localUndo
						or table.find(entries, entry)
						or failedDelete == snapshot
					then snapshot
					else nil
		end,

		setHidden = function(id: string, hidden: boolean): (boolean, string?)
			if not layout or not layout.getHidden or not layout.setHidden then
				return false, "Preset visibility history is unavailable."
			end

			local before, problem = layout.getHidden(id)
			if before == nil then
				return false, problem
			end

			if before == hidden then
				return true, nil
			end

			return record(
				{ kind = "Hide", id = id, before = before, after = hidden },
				if hidden then "PFX: Hide gradient" else "PFX: Show gradient"
			)
		end,

		close = function()
			closed = true
			localDelete = nil

			for _, owned in historyConnections do
				owned:Disconnect()
			end

			table.clear(historyConnections)

			if not deleting and not running then
				dispose()
			end
		end,

		getRoot = function()
			return root
		end,

		isIdle = function(): boolean
			if running or deleting or (root and not attached() and not creationUndone) then
				return false
			end

			for i, entry in entries do
				if (position() >= i + offset) ~= entry.applied then
					return false
				end
			end

			return true
		end,
	}
end

return History
