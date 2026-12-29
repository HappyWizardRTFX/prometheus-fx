--!strict
-- Small functions that several of these parts use.
local Gui = require(script.Parent.Parent.Gui)
local Fold = require(script.Parent.Parent.Parent.editor.PresetNames)
local TextService = game:GetService("TextService")
local Context = require(script.Parent.Context)

local Helpers = {}

Helpers.MIDDOT = "\u{00B7}"

Helpers.EMDASH = "\u{2014}"

Helpers.sectionLabel = {
	Editor = "Curve",
	Emitter = "Emitter",
	Texture = "Texture",
	Theme = "Theme",
	Panel = "Panel",
	Keys = "Keys",
	Mouse = "Mouse",
	Diagnostics = "Diagnostics",
} :: { [string]: string }

function Helpers.textWidth(text: string, size: number, font: Enum.Font): number
	return math.ceil(TextService:GetTextSize(text, size, font, Vector2.new(4096, 40)).X)
end

function Helpers.makeMarkPool(
	parent: Instance,
	position: UDim2,
	size: UDim2,
	zIndex: number
): Context.MarkPool
	local holder = Gui.frame(parent, {
		Name = "TitleMarks",
		Position = position,
		Size = size,
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Interactable = false,
		ZIndex = zIndex,
	})

	return { holder = holder, plates = {} }
end

-- Positions rounded accent highlight plates behind matched substrings via
-- TextService:GetTextSize (using endWidth - pieceWidth so leading spaces keep
-- exact kerning without RichText <mark> dependencies).
function Helpers.renderMarks(pool: Context.MarkPool, label: TextLabel, title: string, tokens: { string })
	pool.holder.Position = label.Position
	pool.holder.Size = label.Size
	local spans: { { first: number, last: number } } = {}

	if #tokens > 0 and #title > 0 then
		if not string.find(title, "[\128-\255]") then
			local lower = string.lower(title)
			local marks: { boolean } = table.create(#title, false)

			for _, token in tokens do
				if not string.find(token, "[\128-\255]") then
					local start = 1

					while true do
						local first, last = string.find(lower, token, start, true)
						if not first or not last then
							break
						end

						for i = first, last do
							marks[i] = true
						end

						start = last + 1
					end
				end
			end

			local i = 1
			while i <= #title and #spans < 5 do
				if marks[i] then
					local j = i
					while j < #title and marks[j + 1] do
						j += 1
					end

					table.insert(spans, { first = i, last = j })
					i = j + 1
				else
					i += 1
				end
			end
		else
			local byteStarts: { number } = {}
			local byteEnds: { number } = {}
			local foldedChars: { string } = {}

			for at, code in utf8.codes(title) do
				table.insert(byteStarts, at)
				table.insert(foldedChars, Fold.key(utf8.char(code)))
			end

			for i = 1, #byteStarts do
				byteEnds[i] = (byteStarts[i + 1] or (#title + 1)) - 1
			end

			local joined = table.concat(foldedChars)
			local charMarks: { boolean } = table.create(#byteStarts, false)

			for _, token in tokens do
				local start = 1

				while true do
					local f, l = string.find(joined, token, start, true)
					if not f or not l then
						break
					end

					local cursor = 1

					for idx, fc in foldedChars do
						local nextCursor = cursor + #fc - 1
						if nextCursor >= f and cursor <= l then
							charMarks[idx] = true
						end

						cursor = nextCursor + 1
					end

					start = l + 1
				end
			end

			local i = 1
			while i <= #byteStarts and #spans < 5 do
				if charMarks[i] then
					local j = i
					while j < #byteStarts and charMarks[j + 1] do
						j += 1
					end

					table.insert(spans, { first = byteStarts[i], last = byteEnds[j] })
					i = j + 1
				else
					i += 1
				end
			end
		end
	end

	local font = label.Font
	local textSize = label.TextSize
	local bounds = Vector2.new(4096, 40)

	for index, span in spans do
		local existing = pool.plates[index]
		local plate: Frame

		if existing then
			plate = existing
		else
			local created = Gui.frame(pool.holder, {
				Name = "Mark" .. index,
				AnchorPoint = Vector2.new(0, 0.5),
				BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
				BackgroundTransparency = 0.74,
				Interactable = false,
				ZIndex = pool.holder.ZIndex,
			})
			Gui.corner(created, 2)

			local stroke = Gui.stroke(created, Gui.tint("accent", Gui.colors.accent), 1)
			stroke.Transparency = 0.76
			pool.plates[index] = created
			plate = created
		end

		local upToEnd = string.sub(title, 1, span.last)
		local piece = string.sub(title, span.first, span.last)
		local endX = TextService:GetTextSize(upToEnd, textSize, font, bounds).X
		local pieceW = TextService:GetTextSize(piece, textSize, font, bounds).X
		local x0 = math.max(0, math.floor(endX - pieceW - 1))
		local w = math.max(4, math.ceil(pieceW + 2))

		plate.Position = UDim2.new(0, x0, 0.5, 0)
		plate.Size = UDim2.fromOffset(w, textSize + 3)
		plate.Visible = true
	end

	for i = #spans + 1, #pool.plates do
		pool.plates[i].Visible = false
	end
end

return Helpers
