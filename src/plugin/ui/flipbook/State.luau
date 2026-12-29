--!strict
-- What the preview shows now.
local Grid = require(script.Parent.Parent.TextureGrid)
local Properties = require(script.Parent.Parent.Parent.studio.FlipbookProperties)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local State = {}

-- Reads the flipbook settings.
function State.create(flip: Context.Context)
	flip.state = Properties.read(nil)
	flip.mode = Helpers.modes.Loop
	flip.columns, flip.rows, flip.speed = 1, 1, Properties.speed(flip.state.FlipbookFramerate)
	flip.showing, flip.frame, flip.phase = false, 0, 0
	flip.heartbeat = nil
	flip.random = Random.new(324)
	flip.grid = Grid.new(flip.canvas, flip.scope)
end

return State
