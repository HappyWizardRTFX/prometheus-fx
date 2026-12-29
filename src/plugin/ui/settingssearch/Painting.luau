--!strict
-- Fills a row with the setting and the found words.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Painting = {}

-- Creates paintRow.
function Painting.create(search: Context.Context)
	local port = search.port

	local function paintRow(row: Context.Row, tokens: { string })
		local entry = row.entry
		local note, fixLabel, repair = nil, nil, nil

		if entry.blocked then
			note, fixLabel, repair = entry.blocked()
		end

		row.title.Text = entry.title
		row.hint.Text = note or (if entry.dynamicHint then entry.dynamicHint() else entry.hint)

		local recordingThis = entry.keyName ~= nil
			and port.recordingAction ~= nil
			and port.recordingAction() == entry.keyName

		row.hint.TextColor3 = if note
			then Tokens.colors.statusText
			elseif recordingThis then Gui.colors.accent
			else Gui.colors.muted

		local right = 10
		local showFix = note ~= nil and repair ~= nil and fixLabel ~= nil
		local fix = row.fix :: TextButton
		fix.Visible = showFix

		if showFix then
			fix.Text = fixLabel :: string
			fix.Size = UDim2.fromOffset(
				math.max(52, Helpers.textWidth(fixLabel :: string, 10, Enum.Font.GothamMedium) + 20),
				22
			)
			right = fix.Size.X.Offset + 18
		end

		if row.switch then
			row.switch.frame.Visible = note == nil

			if note == nil then
				row.switch.render(entry.get ~= nil and entry.get() == true)
				right = 44
			end
		end

		if row.remove and entry.keyName then
			local saving = port.keySaving ~= nil and port.keySaving()
			local hasChord = (search.prefs.shortcuts[entry.keyName] or "") ~= ""
			row.remove.Visible = note == nil
			row.remove.Active = not saving and hasChord
			if row.removeIcon then
				Icons.color(row.removeIcon, if row.remove.Active then Gui.colors.text else Gui.colors.dim)
			end
		end

		if row.button then
			local button = row.button
			button.Visible = note == nil
			local allowed = entry.enabled == nil or entry.enabled()

			if entry.keyName and port.keySaving and port.keySaving() then
				allowed = false
			end

			button.Active = allowed
			button.TextTransparency = if allowed then 0 else 0.45

			if entry.kind == "key" then
				Gui.paint(
					button,
					"BackgroundColor3",
					if recordingThis
						then Gui.tint("selection", Tokens.colors.selFill)
						else Gui.tint("buttonFill", Gui.colors.button)
				)
			end

			if entry.dynamicButton then
				button.Text = entry.dynamicButton()

				local measureFont = if entry.kind == "key"
					then Enum.Font.RobotoMono
					else Enum.Font.GothamMedium

				button.Size = UDim2.fromOffset(
					math.clamp(Helpers.textWidth(button.Text, 10, measureFont) + 18, 52, 140),
					if entry.kind == "key" then 24 else 22
				)
			end

			if note == nil then
				local buttonRight = if row.remove then 36 else 10
				button.Position = UDim2.new(1, -buttonRight, 0, 20)
				right = buttonRight + button.Size.X.Offset + 8
			end
		end

		local height = 40

		if row.choiceBox then
			local shown = note == nil
			row.choiceBox.Visible = shown

			if shown then
				height = 72
				local current = if entry.get then tostring(entry.get()) else ""

				for value, button in row.choices do
					local selected = value == current
					row.strokes[value].Enabled = selected

					Gui.paint(
						button,
						"BackgroundColor3",
						if selected
							then Gui.tint("selection", Tokens.colors.selFill)
							else Gui.tint("panel", Gui.colors.panel)
					)

					button.TextColor3 = if selected then Gui.colors.text else Gui.colors.muted
				end
			end
		end

		if row.example then
			row.example.Position = UDim2.new(1, -(right - 2), 0, 20)
			right += 28
		end

		row.title.Size = UDim2.new(1, -(row.left + right), 0, 18)
		row.hint.Size = UDim2.new(1, -(row.left + right), 0, 13)
		row.root.Size = UDim2.new(1, -6, 0, height)
		Helpers.renderMarks(row.marks, row.title, entry.title, tokens)
	end
	search.paintRow = paintRow
end

return Painting
