--!strict
-- What Shelf.new returns.

local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(shelf: Context.Context)
	local layoutPort = shelf.layoutPort
	local dialog = shelf.dialog
	local showHidden = shelf.showHidden

	return {
		root = shelf.root,
		toggleButton = shelf.toggleButton,
		toggleExpanded = shelf.toggleExpanded,

		isExpanded = function()
			return shelf.expanded
		end,

		footer = shelf.footer,
		trashButton = shelf.trashButton,
		restoreButton = shelf.restoreButton,
		removeGradient = shelf.removeGradient,
		restoreBuiltins = shelf.restoreBuiltins,

		canRestore = function(): boolean
			return not shelf.busy
				and shelf.alive()
				and shelf.input.widget.Enabled
				and next(shelf.restorable(if layoutPort then layoutPort.read() else shelf.layoutPrefs))
					~= nil
		end,

		resetPrompt = dialog.shield,
		resetYes = dialog.accept,
		resetNo = dialog.cancel,
		confirmReset = shelf.confirmReset,
		undoShelf = shelf.undoShelf,
		categories = shelf.categories,
		variants = shelf.variants,
		rows = shelf.rows,
		list = shelf.list,
		actions = shelf.actions,
		selectCategory = shelf.selectCategory,
		applyBuiltin = shelf.applyBuiltin,
		saveCurrent = shelf.saveCurrent,
		hide = shelf.hide,
		restoreHidden = shelf.restoreHidden,
		reorder = shelf.reorder,
		moveToTab = shelf.moveToTab,
		dragPress = shelf.dragPress,
		showHidden = showHidden,
		header = shelf.header,
		hiddenChip = showHidden,
		undoButton = shelf.undoButton,
		undoHidden = shelf.undoHidden,
		toggleHidden = shelf.toggleHidden,
		pulse = shelf.pulse,
		history = shelf.journal,
		key = shelf.key,
		nameKey = shelf.nameKey,
		outside = shelf.outside,
		tabPress = shelf.tabPress,
		tabRight = shelf.tabRight,
		tabMarker = shelf.tabMarker,
		beginTabRename = shelf.beginTabRename,
		commitTabRename = shelf.settleName,

		getTabRenameField = function()
			return if shelf.rename then shelf.rename.field else nil
		end,

		close = shelf.close,
		render = shelf.updateSelection,

		getRecords = function()
			return shelf.records
		end,

		getCategory = function()
			return shelf.categoryIndex(shelf.category)
		end,

		getCategoryKey = function()
			return shelf.category
		end,

		getGeneration = function()
			return shelf.generation
		end,

		getSaveButton = function()
			return shelf.saveButton
		end,

		refresh = function()
			if shelf.refresh() then
				shelf.rebuild()
			end
		end,

		typing = function()
			return shelf.rename ~= nil
		end,
	}
end

return Interface
