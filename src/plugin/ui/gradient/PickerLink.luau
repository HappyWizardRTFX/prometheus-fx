--!strict
-- Connects the color picker to the selected stop.
local Gradient = require(script.Parent.Parent.Parent.Shared.curves.ColorGradient)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local Picker = require(script.Parent.Parent.ColorPicker)
local Draft = require(script.Parent.Parent.TextDraft)
local Chroma = require(script.Parent.Parent.Parent.editor.ColorChroma)
local Context = require(script.Parent.Context)

local PickerLink = {}

-- Creates the picker and keeps its history in step.
function PickerLink.create(editor: Context.Context)
	local scope = editor.scope
	local getSession = editor.getSession
	local hint = editor.hint

	editor.pickerOwner = nil
	local pickerKey: string? = nil
	editor.pickerEpoch = 0
	editor.pickerToken = nil
	editor.lastPickerColor = nil
	local picker = Picker.new(editor.overlay, editor.input, scope, function(color)
		local s = getSession()
		if s and s == editor.pickerOwner and pickerKey and s.epoch == editor.pickerEpoch and not s.ending then
			if not editor.pickerToken and not s.operation and s:begin(nil, true) then
				editor.pickerToken = if s.operation then s.operation.token else nil
			end

			if s.operation and s.operation.token == editor.pickerToken then
				Chroma.forget(pickerKey, s.document.id)
				s:command({
					kind = "Edit",
					keyId = pickerKey,
					color = { r = color.R, g = color.G, b = color.B },
				})
			end
		end
	end, function(cancel, acceptedColor)
		local s = editor.pickerOwner
		local token = editor.pickerToken
		local epoch = editor.pickerEpoch

		editor.pickerOwner = nil
		pickerKey = nil
		editor.pickerToken = nil

		if s and s.operation and s.operation.token == token then
			if cancel then
				s:cancel()
			else
				s:commit()
				s:settle()

				if
					s == getSession()
					and s.epoch == epoch
					and s.lastResult
					and (
						s.lastResult.status == "Applied"
						or s.lastResult.status == "Unchanged"
						or (s.lastResult.status == "Pending" and s.lastResult.authorApplied)
					)
				then
					editor.lastPickerColor = acceptedColor
				end
			end
		end

		editor.render()
	end, function()
		local s = editor.pickerOwner

		return if s
				and s == getSession()
				and s.epoch == editor.pickerEpoch
				and (not editor.pickerToken or (s.operation and s.operation.token == editor.pickerToken))
			then { owner = Draft.owner(s), epoch = s.epoch, revision = s.revision, keyId = pickerKey }
			else nil
	end, editor.palettePort, editor.pickerRectangle)
	editor.picker = picker

	local function settlePickerHistory(): boolean
		local s = editor.pickerOwner
		if not picker.frame.Visible or not s then
			return true
		end

		if not picker.settle() then
			return false
		end

		if s.operation and s.operation.token == editor.pickerToken then
			s:commit()
			s:settle()

			if s.operation then
				return false
			end
		end

		editor.pickerToken = nil
		return true
	end
	editor.settlePickerHistory = settlePickerHistory

	local function pickerPointColor(s: Session.Session, index: number): Color3
		local point = Gradient.at(s.document.source, index)
		return Color3.new(point.r, point.g, point.b)
	end

	local function syncPickerHistory()
		local s = editor.pickerOwner
		if not picker.frame.Visible or not s or s ~= getSession() or editor.pickerToken then
			return
		end

		for index, key in s.document.source.channels.r.keys do
			if key.id == pickerKey then
				editor.pickerEpoch = s.epoch
				picker.open(pickerPointColor(s, index))
				return
			end
		end

		picker.close(true, true)
	end
	editor.syncPickerHistory = syncPickerHistory

	if hint and picker.palette then
		hint(
			picker.palette.trash,
			"Clear the selected saved color. Drag a slot here to delete it; right-click for Clear all saved colors.",
			scope
		)
	end

	local function openPicker()
		editor.closeShelf()

		if not editor.commitFields() then
			return
		end

		local s = getSession()
		if s and s.ending then
			s:settle()
		end

		if not s or not s.activeId or not s:isEditable() then
			return
		end

		local c = s.document.source.channels.r
		if not c then
			return
		end

		for i, key in c.keys do
			if key.id == s.activeId then
				if not s:begin(nil, true) then
					return
				end

				editor.pickerOwner = s
				pickerKey = key.id
				editor.pickerEpoch = s.epoch
				editor.pickerToken = if s.operation then s.operation.token else nil
				picker.open(pickerPointColor(s, i))

				return
			end
		end
	end
	editor.openPicker = openPicker
end

return PickerLink
