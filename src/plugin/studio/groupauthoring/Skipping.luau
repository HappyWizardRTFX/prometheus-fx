--!strict
-- Names the emitters that a change had to leave out.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Contract = require(script.Parent.Contract)
local Members = require(script.Parent.Members)
local Helpers = require(script.Parent.Helpers)

local Skipping = {}

function Skipping.skippedMember(member: Contract.Member, def: Types.PropertyDefinition?): string?
	if member.emitter.Parent ~= member.parent then
		return "reparented"
	end

	return Members.blocked(member.emitter)
		or (if def and Helpers.legacy(member.emitter, def) then "legacy import" else nil)
end

function Skipping.skippedNotice(skips: { string }): string?
	if #skips == 0 then
		return nil
	end

	local first = table.concat(skips, ", ", 1, math.min(3, #skips))
	return "Skipped " .. first .. (if #skips > 3 then (" and %d more"):format(#skips - 3) else "") .. "."
end

return Skipping
