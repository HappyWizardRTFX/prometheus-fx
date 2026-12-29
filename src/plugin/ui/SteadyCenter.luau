--!strict
-- Keeps a small message in the middle of its page without trembling while the panel is resized.
-- Studio shows the previous picture for a frame or two while a dock border moves. A centered part
-- then jumps back by half of every step, so the message stays where it is during the drag and
-- glides to the new middle once the border rests.
local RunService = game:GetService("RunService")
local PanelScale = require(script.Parent.PanelScale)

local SteadyCenter = {}

local restSeconds = 0.12
local glideSeconds = 0.16

-- Docking the panel or opening a section changes the size at once. That is not a drag.
local largestDragStep = 100

-- Every part of the message is rounded to the screen on its own. A step of two pixels is a whole
-- number of screen pixels at 100, 150 and 200 percent Windows scaling, so the parts move as one.
local pixelStep = 2

local function snapped(point: Vector2): Vector2
	return Vector2.new(
		math.round(point.X / pixelStep) * pixelStep,
		math.round(point.Y / pixelStep) * pixelStep
	)
end

local function pixels(gui: GuiObject): Vector2
	return PanelScale.pixelFrame(gui).size
end

-- `heightShare` is the height of the message center as a share of the page height.
function SteadyCenter.attach(page: GuiObject, message: GuiObject, heightShare: () -> number)
	message.AnchorPoint = Vector2.zero

	local corner: Vector2? = nil
	local pageSize = pixels(page)
	local resizedAt = 0
	local glideFrom: Vector2? = nil
	local follow: RBXScriptConnection? = nil

	local function middle(): Vector2
		return snapped(pixels(page) * Vector2.new(0.5, heightShare()) - pixels(message) / 2)
	end

	-- An offset holds only whole units, and one unit is 1.1 pixels at the usual panel size.
	-- The remaining part of a pixel goes into the share of the page.
	-- A resting message is tied to the middle, so a sudden new size needs no extra frame.
	local function place(target: Vector2, tiedTo: Vector2)
		corner = target

		local scale, size = PanelScale.scaleOf(page), pixels(page):Max(Vector2.one)
		local distance = target - size * tiedTo
		local units = (distance / scale):Floor()
		local share = tiedTo + (distance - units * scale) / size
		message.Position = UDim2.new(share.X, units.X, share.Y, units.Y)
	end

	local function placeInMiddle()
		place(middle(), Vector2.new(0.5, heightShare()))
	end

	local function stop()
		if follow then
			follow:Disconnect()
			follow = nil
		end

		glideFrom = nil
	end

	local function placeNow()
		stop()
		placeInMiddle()
	end

	-- A page that became smaller than the message position must not cut the message off.
	local function insidePage(point: Vector2): Vector2
		local room = (pixels(page) - pixels(message)):Max(Vector2.zero)
		return point:Min((room / pixelStep):Floor() * pixelStep)
	end

	local function advance()
		local resting = os.clock() - resizedAt - restSeconds
		if resting < 0 then
			return
		end

		local from = glideFrom or corner or middle()
		glideFrom = from

		local left = 1 - math.min(1, resting / glideSeconds)
		if left == 0 then
			placeNow()
		else
			place(snapped(from:Lerp(middle(), 1 - left * left)), Vector2.zero)
		end
	end

	local function resized()
		local step = pixels(page) - pageSize
		pageSize = pixels(page)

		local jumped = math.max(math.abs(step.X), math.abs(step.Y)) > largestDragStep
		if jumped or not page.Visible or not corner then
			placeNow()
			return
		end

		resizedAt = os.clock()
		glideFrom = nil
		place(insidePage(corner), Vector2.zero)

		if not follow then
			follow = RunService.Heartbeat:Connect(advance)
		end
	end

	page:GetPropertyChangedSignal("AbsoluteSize"):Connect(resized)
	page:GetPropertyChangedSignal("Visible"):Connect(placeNow)
	message:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeNow)
	page.Destroying:Connect(stop)
	placeNow()
end

return SteadyCenter
