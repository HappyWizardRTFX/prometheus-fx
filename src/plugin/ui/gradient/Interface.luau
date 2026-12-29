--!strict
-- What View.new returns.
local Builtins = require(script.Parent.Parent.Parent.editor.ColorPresets)
local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(editor: Context.Context)
	local root = editor.root
	local picker = editor.picker
	local openPicker = editor.openPicker
	local time = editor.time
	local hex = editor.hex
	local apply = editor.apply
	local shelf = editor.shelf

	return {
		typing = function()
			return time:IsFocused() or hex:IsFocused() or picker.typing() or shelf.typing()
		end,

		root = root,

		setVisible = function(visible: boolean)
			if visible and not root.Visible then
				editor.selectFirst = true
			end

			if not visible then
				editor.rampLayout.close()
			end

			root.Visible = visible
			editor.fitColor()
		end,

		message = editor.message,
		timeDraft = editor.timeDraft,
		hexDraft = editor.hexDraft,
		render = editor.render,
		picker = picker,

		closePicker = function(cancel: boolean?, force: boolean?)
			editor.rampLayout.close()
			shelf.close()
			picker.close(cancel ~= false, force)
		end,

		commitDrafts = editor.commitFields,
		settlePickerHistory = editor.settlePickerHistory,
		syncPickerHistory = editor.syncPickerHistory,
		markers = editor.markers,
		scrollStops = editor.stopStrip.scroll,
		library = shelf.getRecords(),
		applyPreset = apply,
		applyBuiltin = shelf.applyBuiltin,
		shelf = shelf,
		controls = {
			swatchAction = editor.swatchAction,
			deleteAction = editor.deleteAction,
			time = time,
			color = editor.swatch,
			hex = hex,
			deleteStop = editor.remove,
			deleteStopOutline = editor.removeOutline,
			deleteStopMinus = editor.removeMinus,
			stopHint = editor.selectedHint,
			categories = shelf.categories,
			variants = shelf.variants,
			mine = shelf.rows,
			openPicker = openPicker,
			pressRamp = editor.pressRamp,

			pressEmpty = function(event: InputObject)
				editor.deferEmptySpacePress(root, event, true)
			end,

			resize = editor.rampLayout,
			pressMarker = editor.press,
			timeNumeric = editor.timeNumeric,
			pointTitle = editor.stopTitle,
		},

		reset = function()
			return apply(Builtins.white)
		end,

		openPicker = openPicker,
		time = time,
		hex = hex,
	}
end

return Interface
