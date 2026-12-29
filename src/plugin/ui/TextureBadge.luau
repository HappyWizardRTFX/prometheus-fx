--!strict
local TextService = game:GetService("TextService")
local Gui = require(script.Parent.Gui)

local Badge = {}

type State = "File" | "Trying" | "Uploaded" | "Recent" | "Emitter"

local lines = {
	File = { "FROM DISK", "preview only" },
	Trying = { "TRYING ON", "in place" },
	Uploaded = { "UPLOADED", "rbxassetid" },
	Recent = { "RECENT", "preview only" },
	Emitter = { "ON EMITTER" },
}

local function width(text: string, size: number, font: Enum.Font): number
	return TextService:GetTextSize(text, size, font, Vector2.new(4096, 100)).X
end

function Badge.new(canvas: Frame)
	local frame = Gui.frame(canvas, {
		Name = "SourceBadge",
		Position = UDim2.fromOffset(6, 6),
		BackgroundColor3 = Gui.tint("textureWell", Gui.colors.textureWell),
		BackgroundTransparency = 0.15,
		Interactable = false,
		ZIndex = 4,
		Visible = false,
	})
	Gui.corner(frame, 5)

	local function line(name: string, y: number, font: Enum.Font): TextLabel
		return Gui.label(frame, {
			Name = name,
			Position = UDim2.fromOffset(6, y),
			Size = UDim2.new(1, -12, 0, 13),
			Font = font,
			TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 5,
		})
	end

	local top = line("TopLine", 3, Enum.Font.GothamBold)
	local bottom = line("BottomLine", 16, Enum.Font.GothamMedium)
	local lastState: State? = nil
	local badgeWidth = 0

	return {
		frame = frame,

		set = function(state: State?): boolean
			local changed = state ~= lastState

			if state then
				local color = if state == "Emitter"
					then Gui.colors.muted
					elseif state == "Uploaded" or state == "Recent" then Gui.colors.accent
					else Gui.colors.curve
				Gui.paint(top, "TextColor3", color)
				Gui.paint(bottom, "TextColor3", color)
			end

			if not changed then
				return false
			end

			lastState = state
			frame.Visible = state ~= nil

			if not state then
				badgeWidth = 0
				return true
			end

			local label, detail = lines[state][1], lines[state][2]
			local size, topWidth = 10, width(label, 10, top.Font)
			local detailWidth = if detail then width(detail, 10, bottom.Font) else 0
			if topWidth < detailWidth then
				for candidate = 13, 11, -1 do
					local measured = width(label, candidate, top.Font)
					if measured <= detailWidth then
						size, topWidth = candidate, measured
						break
					end
				end
			end

			top.Text, top.TextSize = label, size
			bottom.Text, bottom.Visible = detail or "", detail ~= nil
			badgeWidth = math.ceil(math.max(topWidth, detailWidth)) + 12
			frame.Size = UDim2.fromOffset(badgeWidth, if detail then 32 else 19)

			return true
		end,

		inset = function(): number
			return math.max(badgeWidth, 56) + 12
		end,
	}
end

return Badge
