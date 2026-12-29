--!strict
local Session = require(script.Parent.EditorSession)

local Cycle = {}
function Cycle.new()
	local owner: Session.Session? = nil
	local epoch, revision, index = -1, -1, 0
	local name = ""

	return {
		next = function(s: Session.Session, preset: string, count: number): number
			return if owner == s
					and epoch == s.epoch
					and revision == s.revision
					and name == preset
				then index % count + 1
				else 1
		end,

		applied = function(s: Session.Session, preset: string, variant: number)
			owner, epoch, revision, name, index = s, s.epoch, s.revision, preset, variant
		end,
	}
end

return Cycle
