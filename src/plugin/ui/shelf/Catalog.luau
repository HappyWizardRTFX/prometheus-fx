--!strict
-- Which gradients a tab shows, and in what order.
local Builtins = require(script.Parent.Parent.Parent.editor.ColorPresets)
local Read = require(script.Parent.Parent.Parent.studio.SettingsRead)
local PresetLayout = require(script.Parent.Parent.Parent.editor.PresetLayout)
local Context = require(script.Parent.Context)

local Catalog = {}

-- Creates the functions that list and move gradients.
function Catalog.create(shelf: Context.Context)
	local layoutPort = shelf.layoutPort
	local clearToast = shelf.clearToast
	local alive = shelf.alive

	local function allItems(): { any }
		local items: { any } = {}

		for index, preset in Builtins.builtins do
			for variant, points in preset.variants do
				table.insert(items, {
					id = "builtin:" .. index .. ":" .. variant,
					home = PresetLayout.tabs[index],
					category = index,
					variant = variant,
					points = points,
				})
			end
		end

		for _, record in shelf.records do
			table.insert(
				items,
				{ id = "mine:" .. record.id, home = "mine", record = record, points = record.points }
			)
		end

		return items
	end
	shelf.allItems = allItems

	local function itemTab(item: any, prefs: PresetLayout.Layout): string
		local placed = if prefs.placement then prefs.placement[item.id] else nil
		return if placed and table.find(PresetLayout.tabs, placed) then placed else item.home
	end
	shelf.itemTab = itemTab

	local function catalogFor(tabKey: string, prefs: PresetLayout.Layout): { any }
		local items: { any } = {}
		local ranks = {}

		for i, id in prefs.order do
			ranks[id] = i
		end

		for i, item in allItems() do
			if
				itemTab(item, prefs) == tabKey
				and not (item.category and table.find(prefs.removed or {}, item.id))
			then
				item.rank = ranks[item.id] or (257 + i)
				table.insert(items, item)
			end
		end

		table.sort(items, function(a, b)
			return a.rank < b.rank
		end)

		return items
	end

	local function catalog(): { any }
		return catalogFor(shelf.category, shelf.layoutPrefs)
	end
	shelf.catalog = catalog

	local function saveLayout(
		after: PresetLayout.Layout,
		before: PresetLayout.Layout?,
		tabsOnly: boolean?,
		nativeLabel: string?,
		ranks: { [string]: boolean }?
	): (boolean, any?, string?)
		local ok, problem = true, nil
		local entry: any = nil
		local epoch = shelf.generation

		shelf.busy = true

		if nativeLabel then
			ok, problem, entry =
				shelf.journal.changeLayout(before or shelf.layoutPrefs, after, nativeLabel, ranks)
		elseif layoutPort then
			ok, problem = layoutPort.write(before or shelf.layoutPrefs, after)
		end

		shelf.busy = false
		shelf.layoutPrefs = if layoutPort then layoutPort.read() else after

		if nativeLabel and not entry then
			clearToast()
			shelf.status(false, problem)
			return false, nil, problem
		end

		if alive() and epoch == shelf.generation then
			shelf.message.Text = if ok
				then "Preset layout saved"
				else problem or "Could not save preset layout"

			if tabsOnly then
				clearToast()
				shelf.styleTabs()
				shelf.layoutTabs()
			else
				shelf.rebuild()
			end
		end

		return ok, entry, problem
	end
	shelf.saveLayout = saveLayout

	local function moveToTab(id: string, target: string, baseline: PresetLayout.Layout?): boolean
		if shelf.busy or not alive() or not shelf.categoryKey(target) or target == shelf.category then
			return false
		end

		local before = baseline or shelf.layoutPrefs
		local item

		for _, candidate in catalogFor(shelf.category, before) do
			if candidate.id == id then
				item = candidate
				break
			end
		end

		if not item then
			return false
		end

		local after = Read.copy(before)
		after.placement = after.placement or {}
		after.placement[id] = if target == item.home then nil else target

		local index = table.find(after.order, id)
		if index then
			table.remove(after.order, index)
		end

		for _, other in catalogFor(target, before) do
			if other.id ~= id and not table.find(after.order, other.id) then
				table.insert(after.order, other.id)
			end
		end

		table.insert(after.order, id)
		local epoch = shelf.generation
		local ok, entry, problem = saveLayout(after, before, false, "PFX: Move gradient", { [id] = true })
		if entry and shelf.shown() and shelf.generation == epoch + 1 then
			shelf.showToast(
				id,
				if ok then "Gradient moved" else problem or "Could not move gradient",
				{ entry = entry }
			)
		end

		return ok
	end
	shelf.moveToTab = moveToTab
end

return Catalog
