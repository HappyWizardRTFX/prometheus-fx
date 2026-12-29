--!strict
-- Writes typed values and gradients from the shelf.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Gradient = require(script.Parent.Parent.Parent.Shared.curves.ColorGradient)
local Store = require(script.Parent.Parent.Parent.studio.DocumentStore)
local Gui = require(script.Parent.Parent.Gui)
local Shelf = require(script.Parent.Parent.ColorPresetShelf)
local Chroma = require(script.Parent.Parent.Parent.editor.ColorChroma)
local Context = require(script.Parent.Context)

local Applying = {}

-- Creates the message, the shelf and the functions that write.
function Applying.create(editor: Context.Context)
	local getSession = editor.getSession
	local root = editor.root
	local picker = editor.picker

	local message = Gui.label(root, {
		Name = "GradientLibraryMessage",
		Text = "",
		Position = UDim2.fromOffset(18, 5),
		Size = UDim2.new(1, -36, 0, 18),
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextMinimum = 3,
	})
	editor.message = message

	editor.commitFields = function(): boolean
		for _, item in
			{ { box = editor.time, draft = editor.timeDraft }, { box = editor.hex, draft = editor.hexDraft } }
		do
			if (item.box:IsFocused() or item.draft.lease.pending) and not item.draft.commit() then
				local s = getSession()
				if s then
					s.message = "Correct or cancel the Color Time/Hex edit first."
					s:emit()
				end

				return false
			end

			item.draft.cancel()
			item.box:ReleaseFocus(false)
		end

		return true
	end

	local function apply(points: { Types.ColorPoint }): boolean
		if picker.frame.Visible or not editor.commitFields() then
			return false
		end

		local s = getSession()
		if not s or not s:isEditable() then
			return false
		end

		local beforeDocId = s.document.id
		local ok =
			editor.perform({ kind = "Replace", preset = Gradient.document(points, s.definition, Store.id) })
		if ok then
			Chroma.forgetDocument(beforeDocId)
			s:select({}, nil)
		end

		return ok
	end
	editor.apply = apply

	local shelf = Shelf.new(
		root,
		editor.scope,
		editor.input,
		editor.pluginInstance,
		getSession,
		apply,
		function()
			return not picker.frame.Visible and editor.commitFields()
		end,
		message,
		editor.hint,
		editor.layoutPort
	)
	editor.shelf = shelf
	editor.closeShelf = shelf.close
	editor.actionGeneration = shelf.getGeneration
end

return Applying
