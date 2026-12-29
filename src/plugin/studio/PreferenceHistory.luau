--!strict
local Read = require(script.Parent.SettingsRead)
local Store = require(script.Parent.PreferenceStore)
local QuickCodec = require(script.Parent.Parent.editor.QuickFavoriteCodec)
local ColorRamp = require(script.Parent.Parent.editor.ColorRampLayout)

local History = {}

-- A local snapshot excludes libraries and workspace data. They have their own
-- commands and conflict checks. These names are preference wire fields.
local fields = string.split(
	"snap snapStep pathLines pathThickness pathColor pathCustom snapHeldGlow autoShrink edgeBehavior dragValues modeFeedback autoGameScript railWidth railTopCount propertyOrder inspectorHeight keyShapeBar showTooltips newLeftMenu newRightMenu lifeStrip lifeStripTexture textureCopyLabel flipbookSync bumpAtLimits refitOnRelease growSpeed emitterLayout emitterTimeline newEffectTexture themeTint emptySelection otherSelection effectTimer settingsWidth settingsHeight settingsX settingsY pathsWidth pathsHeight pathsX pathsY colorPickerWidth colorPickerHeight colorPickerX colorPickerY inGameWidth inGameHeight inGameX inGameY exampleWidth exampleHeight confirmWidth confirmHeight popupScale settingsScale colorRamp panelScale themeMode accent accentCustom lightBrightness crossing keepInRange newKeyShape newKeyTangents envelopeFill gridStyle mouse shortcuts toleranceRecords fitModeRecords creationMode",
	" "
)

function History.new(
	model: any,
	store: any,
	timeline: any,
	refresh: (any) -> (),
	canReplay: (({ any }) -> boolean)?
)
	local function snapshot(source: any?)
		local prefs = source or model
		local wire, selected = Store.pack(prefs), {}

		for _, field in fields do
			selected[field] = if field == "toleranceRecords"
				then prefs.tolerances
				elseif field == "fitModeRecords" then prefs.fitModes
				else wire[field]
		end

		return Read.copy(selected)
	end

	local baseline = snapshot()
	local function sync()
		baseline = snapshot()
	end

	local function changes(beforeState: any, current: any, reset: boolean?)
		local edits = {}
		local function add(field: string, member: string?, before: any, after: any)
			if not Read.equal(before, after) then
				table.insert(
					edits,
					{ field = field, member = member, before = Read.copy(before), after = Read.copy(after) }
				)
			end
		end

		for _, field in fields do
			if
				field == "mouse"
				or field == "shortcuts"
				or field == "toleranceRecords"
				or field == "fitModeRecords"
			then
				for member, value in current[field] do
					add(field, member, beforeState[field][member], value)
				end

				for member, value in beforeState[field] do
					if current[field][member] == nil then
						add(field, member, value, nil)
					end
				end
			else
				add(field, nil, beforeState[field], current[field])
			end
		end

		if reset then
			if
				not Read.equal(beforeState.railOrder, current.railOrder)
				or not Read.equal(beforeState.railHidden, current.railHidden)
			then
				-- A column reset owns order and visibility as one state.
				for _, field in { "railOrder", "railHidden" } do
					table.insert(edits, {
						field = field,
						before = Read.copy(beforeState[field]),
						after = Read.copy(current[field]),
					})
				end
			end

			add("showMutedInExplorer", nil, beforeState.showMutedInExplorer, current.showMutedInExplorer)
			add("quickMenu", nil, beforeState.quickMenu, current.quickMenu)
		end

		return edits
	end

	local function remember(name: string, edits: { any }, receipt: Store.SaveReceipt?)
		local function valid(): boolean
			if receipt then
				if receipt.confirmed == nil then
					return true
				elseif not receipt.confirmed then
					return false
				end

				edits = changes(snapshot(receipt.before), snapshot(receipt.after))
				receipt = nil
			end

			return #edits > 0
		end

		if not valid() then
			return
		end

		local function replay(backwards: boolean): boolean
			if receipt and receipt.confirmed == nil and not store:confirm() then
				return false
			end

			if not valid() or (canReplay and not canReplay(edits)) then
				return false
			end

			local ok = store:patchUserSettings(model, edits, backwards)
			if ok then
				sync()
				refresh(edits)
			end

			return ok
		end

		local label = (name:gsub("(%l)(%u)", "%1 %2"))
		timeline.record(label, function()
			return replay(true)
		end, function()
			return replay(false)
		end, valid)
	end

	local function patch(name: string, edits: { any }): (boolean, string?)
		if #edits == 0 then
			return true, nil
		end

		local ok, reason = store:patchUserSettings(model, edits, false)
		if ok then
			sync()
			remember(name, edits)
		end

		return ok, reason
	end

	return {
		patch = patch,

		record = function(name: string, before: any?, after: any?, receipt: Store.SaveReceipt?)
			local current = snapshot()
			local edits = changes(
				if before then snapshot(before) else baseline,
				if after then snapshot(after) else current
			)

			baseline = current
			remember(name, edits, receipt)
		end,

		resizeColorRamp = function(expected: ColorRamp.Saved?, desired: ColorRamp.Saved?): (boolean, string?)
			if Read.equal(expected, desired) then
				return true, nil
			end

			return patch(
				"Color gradient size",
				{ { field = "colorRamp", before = expected, after = desired } }
			)
		end,

		reset = function(factory: any): (boolean, string?)
			local actual, defaults = snapshot(), snapshot(factory)
			local menu = if model.quickMenu == nil then factory.quickMenu else model.quickMenu
			if not QuickCodec.valid(menu) then
				return false, "Unsupported Quick menu format"
			end

			actual.quickMenu, defaults.quickMenu = menu, factory.quickMenu

			for _, field in { "railOrder", "railHidden", "showMutedInExplorer" } do
				actual[field], defaults[field] = model[field], factory[field]
			end

			local edits = changes(actual, defaults, true)
			if #edits == 0 then
				return true, nil
			end

			local ok, reason = store:patchUserSettings(model, edits, false)
			if not ok then
				return false, reason
			end

			sync()
			refresh(edits)
			remember("Reset all settings", edits)

			return true, nil
		end,

		sync = sync,
	}
end

return History
