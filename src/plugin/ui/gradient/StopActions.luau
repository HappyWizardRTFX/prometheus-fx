--!strict
-- What the buttons of the selected stop do.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Action = require(script.Parent.Parent.ActionLease)
local Draft = require(script.Parent.Parent.TextDraft)
local Context = require(script.Parent.Context)

local StopActions = {}

-- Connects the color button and Remove.
function StopActions.create(editor: Context.Context)
	local input = editor.input
	local scope = editor.scope
	local picker = editor.picker
	local swatch = editor.swatch
	local remove = editor.remove

	local function active(): (Session.Session?, Types.Key?)
		local s = editor.getSession()
		if not s or s.document.source.kind ~= "ColorGradient" then
			return nil, nil
		end

		for _, k in s.document.source.channels.r.keys do
			if k.id == s.activeId then
				return s, k
			end
		end

		return s, nil
	end
	editor.active = active

	local function context(): Draft.Context?
		local s, k = active()

		return if s
				and k
				and not picker.frame.Visible
			then { owner = Draft.owner(s), epoch = s.epoch, revision = s.revision, keyId = k.id }
			else nil
	end
	editor.context = context

	local function beforeAction(_right: boolean): boolean
		return editor.commitFields()
	end

	local swatchAction = Action.bind(
		swatch,
		scope,
		input,
		context,
		function()
			return editor.actionGeneration()
		end,
		beforeAction,
		function()
			editor.openPicker()
			return picker.frame.Visible
		end
	)
	editor.swatchAction = swatchAction

	local deleteAction = Action.bind(
		remove,
		scope,
		input,
		context,
		function()
			return editor.actionGeneration()
		end,
		beforeAction,
		function()
			local s, k = active()

			return s ~= nil
				and k ~= nil
				and s:isEditable()
				and editor.perform({
					kind = "Delete",
					keyId = k.id,
					ids = if s.selection[k.id] then table.clone(s.selection) else nil,
				})
		end
	)
	editor.deleteAction = deleteAction

	Registry.control(
		swatch,
		scope,
		"Color.EditStop",
		"Edit selected color stop",
		"Color",
		"Color",
		swatchAction.invoke
	)

	Registry.control(
		remove,
		scope,
		"Color.DeleteStop",
		"Delete selected color stop",
		"Color",
		"RemovePoint",
		deleteAction.invoke
	)
end

return StopActions
