--!strict
-- Finds the settings that match.
local Names = require(script.Parent.Parent.Parent.editor.ShortcutNames)
local Fold = require(script.Parent.Parent.Parent.editor.PresetNames)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Refreshing = {}

local contextPages = { "Editor", "Emitter", "Texture" }

local visiblePages = { "Theme", "Panel", "Keys", "Mouse", "Diagnostics" }

local function tokenize(query: string): { string }
	local tokens = {}

	for token in string.gmatch(Fold.key(query), "%S+") do
		if #tokens >= 8 then
			break
		end

		table.insert(tokens, token)
	end

	return tokens
end

-- Creates refresh.
function Refreshing.create(search: Context.Context)
	local port = search.port
	local entries = search.entries
	local messageTitle = search.messageTitle
	local messageHint = search.messageHint
	local footnote = search.footnote
	local paintSectionHeader = search.paintSectionHeader

	search.lastCounts = {}

	local function placeDots(counts: { [string]: number })
		local descriptor = port.context()

		for name, dot in search.dots do
			local button: TextButton? = port.tabButtons[name]
			local key = if name == "Editor" then descriptor.page else name
			if not search.active or not button or not button.Visible or (counts[key] or 0) == 0 then
				dot.Visible = false
				continue
			end

			dot.Visible = true
			dot.Position = button.Position + UDim2.fromOffset(button.Size.X.Offset - 10, 5)
		end
	end
	search.placeDots = placeDots

	local function refresh()
		if not search.active then
			return
		end

		local tokens = tokenize(search.box.Text)
		local descriptor = port.context()
		local current = port.currentPage()
		local groups = { current }
		local hidden: { [string]: boolean } = {}

		for _, name in contextPages do
			if name ~= descriptor.page then
				hidden[name] = true

				if name ~= current then
					table.insert(groups, name)
				end
			end
		end

		for _, name in { descriptor.page, table.unpack(visiblePages) } do
			if not table.find(groups, name) and not hidden[name] then
				table.insert(groups, name)
			end
		end

		local rank: { [string]: number } = {}

		for index, name in groups do
			rank[name] = index
		end

		local counts: { [string]: number } = {}
		local total = 0
		local matched: { [Context.Entry]: boolean } = {}

		if #tokens > 0 then
			for _, entry in entries do
				local haystack = entry.folded

				if entry.keyName then
					local chord = search.prefs.shortcuts[entry.keyName] or ""
					if chord ~= "" then
						haystack ..= " " .. Fold.key(chord .. " " .. Names.display(chord))
					end
				end

				if entry.dynamicHint or entry.dynamicButton then
					haystack ..= " " .. Fold.key(
						(if entry.dynamicHint then entry.dynamicHint() else "")
							.. " "
							.. (if entry.dynamicButton then entry.dynamicButton() else "")
					)
				end

				local recordingEntry = entry.keyName ~= nil
					and port.recordingAction ~= nil
					and port.recordingAction() == entry.keyName

				local ok = rank[entry.page] ~= nil

				if not recordingEntry then
					for _, token in tokens do
						if not ok then
							break
						end

						ok = string.find(haystack, token, 1, true) ~= nil
					end
				end

				if ok then
					matched[entry] = true
					counts[entry.page] = (counts[entry.page] or 0) + 1
					total += 1
				end
			end
		end

		for _, entry in entries do
			local row = search.rows[entry.id]

			if matched[entry] then
				row = row or search.makeRow(entry)
				local titleHit = false
				local foldedTitle = Fold.key(entry.title)

				for _, token in tokens do
					if string.find(foldedTitle, token, 1, true) then
						titleHit = true
						break
					end
				end

				row.root.LayoutOrder = rank[entry.page] * 10000 + (if titleHit then 0 else 5000) + entry.order
				search.paintRow(row, tokens)
				row.root.Visible = true
			elseif row then
				row.root.Visible = false
			end
		end

		local hiddenNames = {}

		for _, made in search.headers do
			made.root.Visible = false
		end

		for index, page in groups do
			if (counts[page] or 0) == 0 then
				continue
			end

			local made = search.sectionHeader(page)
			made.root.LayoutOrder = index * 10000 - 1
			made.root.Size = UDim2.new(1, -6, 0, if index == 1 then 24 else 30)

			if page == current then
				paintSectionHeader(page, "current", "Current tab", tokens)
			elseif hidden[page] then
				paintSectionHeader(page, "hidden", "Hidden in " .. (descriptor.label or "this view"), tokens)
				table.insert(hiddenNames, Helpers.sectionLabel[page])
			else
				paintSectionHeader(page, "none", "", tokens)
			end

			made.root.Visible = true
		end

		search.message.Visible = total == 0

		if #tokens == 0 then
			messageTitle.Text = "Type to search every setting"
			messageHint.Text = "Try size, theme, emitter or shortcut."
		else
			messageTitle.Text = "No matching settings"
			messageHint.Text = "Try another word, like size, theme or key."
		end

		search.count.Text = if #tokens == 0 then "" else tostring(total)
		footnote.Text = if #hiddenNames > 0
			then "Includes " .. table.concat(hiddenNames, " & ") .. " settings"
			else ""
		footnote.Visible = search.active and footnote.Text ~= ""
		search.lastCounts = counts

		placeDots(counts)
	end
	search.refresh = refresh
end

return Refreshing
