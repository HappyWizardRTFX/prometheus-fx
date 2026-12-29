--!strict
-- Reads and changes the saved curves.
local Library = require(script.Parent.Parent.Parent.editor.CurveLibrary)
local Read = require(script.Parent.Parent.Parent.studio.SettingsRead)
local Draft = require(script.Parent.Parent.TextDraft)
local Context = require(script.Parent.Context)

local Storage = {}

-- Creates read and change.
function Storage.create(library: Context.Context)
	local ports = library.ports
	local current = library.current
	local clearUndo = library.clearUndo

	local function read(): boolean
		local latest, problem = ports.read()
		local decoded, invalid = Library.decode(latest)
		library.readable, library.rowError = decoded ~= nil, problem or invalid

		if decoded then
			library.wire, library.model = latest :: string, decoded
		end

		return library.readable
	end
	library.read = read

	local function change(
		nextModel: Library.Model,
		message: string,
		oldContext: Draft.Context?,
		offerUndo: boolean?
	): boolean
		if library.busy or not library.readable or not current(oldContext) then
			return false
		end

		if Read.equal(nextModel, library.model) then
			return true
		end

		local desired, problem = Library.encode(nextModel)
		if not desired then
			ports.message(problem or "Could not prepare curve library")
			return false
		end

		if desired == library.wire then
			return true
		end

		local before, epoch = library.wire, library.generation
		library.busy = true
		ports.message("Saving curve library...")

		local ok, failed = ports.patch(before, desired, function()
			return current(oldContext) and library.generation == epoch
		end)

		library.busy = false

		if not ok then
			ports.message(failed or "Curve library was not saved")
			return false
		end

		library.wire, library.model = desired, nextModel
		clearUndo()

		if ports.record then
			library.sharedUndo =
				ports.record(if message == "Curve moved" then "Move curve tab" else message, before, desired)
		end

		if offerUndo ~= false then
			library.undoBefore, library.undoExpected = before, desired
			library.toastText.Text, library.toast.Visible = message, true
			library.view.root:SetAttribute("CurveNotice", true)
			library.placeToast()

			library.undoTask = task.delay(2.5, function()
				library.undoTask = nil
				clearUndo()
			end)
		end

		ports.message(if offerUndo == false then message else "")
		library.rebuild()
		return true
	end
	library.change = change
end

return Storage
