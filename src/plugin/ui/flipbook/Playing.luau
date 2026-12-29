--!strict
-- Draws one frame and moves to the next.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Playing = {}

-- Creates the functions that draw and play.
function Playing.create(flip: Context.Context)
	local sheet = flip.sheet
	local play = flip.play
	local playIcon = flip.playIcon
	local stopIcon = flip.stopIcon
	local caption = flip.caption

	local function paint()
		local enabled, playing = flip.state.FlipbookLayout ~= Helpers.layouts.None, flip.heartbeat ~= nil
		flip.layout.Visible, play.Visible, caption.Visible =
			flip.showing, flip.showing and enabled and flip.columns * flip.rows > 1, flip.showing and enabled

		Icons.color(flip.layoutIcon, if enabled then Gui.colors.accent else Gui.colors.muted)
		Icons.color(playIcon, Gui.colors.muted)
		Icons.color(stopIcon, Gui.colors.accent)
		playIcon.Visible, stopIcon.Visible = not playing, playing
		caption.TextColor3 = Gui.colors.muted
		caption.Text = if playing
			then string.format("%d / %d", flip.frame + 1, flip.columns * flip.rows)
			else string.format("%d×%d", flip.columns, flip.rows)

		play:SetAttribute("Hint", if playing then "Stop: show the whole sheet" else "Play flipbook")
	end
	flip.paint = paint

	local function positionFrame()
		sheet.Size = UDim2.fromScale(flip.columns, flip.rows)
		sheet.Position = UDim2.fromScale(-(flip.frame % flip.columns), -math.floor(flip.frame / flip.columns))
		caption.Text = string.format("%d / %d", flip.frame + 1, flip.columns * flip.rows)
	end
	flip.positionFrame = positionFrame

	local function advance(dt: number)
		if flip.speed <= 0 or flip.speed ~= flip.speed or flip.speed >= math.huge then
			return
		end

		local total, nextFrame = flip.columns * flip.rows, flip.frame
		if total <= 1 then
			return
		end

		if flip.mode == Helpers.modes.OneShot then
			flip.phase = (flip.phase + dt) % ((total - 1) / flip.speed + 0.5)
			nextFrame = math.min(total - 1, math.floor(flip.phase * flip.speed))
		elseif flip.mode == Helpers.modes.Random then
			local elapsed = flip.phase + dt * flip.speed
			flip.phase = elapsed % 1

			if elapsed >= 1 then
				nextFrame = flip.random:NextInteger(0, total - 1)
			end
		else
			local pingPong = flip.mode == Helpers.modes.PingPong
			local period = if pingPong then 2 * (total - 1) else total
			flip.phase = (flip.phase + dt * flip.speed) % period
			local index = math.floor(flip.phase)
			nextFrame = if pingPong then total - 1 - math.abs(total - 1 - index) else index
		end

		if nextFrame ~= flip.frame then
			flip.frame = nextFrame
			positionFrame()
		end
	end
	flip.advance = advance

	local function stop(): boolean
		if not flip.heartbeat then
			return false
		end

		flip.heartbeat:Disconnect()
		flip.heartbeat = nil
		flip.frame, flip.phase = 0, 0
		sheet.Image = ""
		flip.window.Visible = false
		paint()

		return true
	end
	flip.stop = stop
end

return Playing
