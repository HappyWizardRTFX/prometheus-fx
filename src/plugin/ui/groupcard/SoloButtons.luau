--!strict
-- Solo for the whole list.

local Context = require(script.Parent.Context)

local SoloButtons = {}

-- Creates the Solo functions.
function SoloButtons.create(card: Context.Context)
	local ports = card.ports

	local function settle(): boolean
		return ports.settle()
	end
	card.settle = settle

	local function soloAllState(eligible: { any }?): (boolean, boolean)
		if not ports.members or not ports.soloState or not ports.soloAll then
			return false, false
		end

		local hasEligible, allSoloed = false, true

		for _, emitter in ports.members() do
			local state = ports.soloState(emitter)
			if state ~= "outside" and state ~= "blocked" then
				hasEligible = true

				if eligible then
					table.insert(eligible, emitter)
				end

				if state ~= "solo" then
					if not eligible then
						return false, true
					end

					allSoloed = false
				end
			end
		end

		return hasEligible and allSoloed, hasEligible
	end
	card.soloAllState = soloAllState

	-- The right button on Solo all clears Solo for every eye in this list (all visible, none soloed).
	local function clearSolo(): boolean
		local eligible = {}
		local _, hasEligible = soloAllState(eligible)
		if not hasEligible then
			return false
		end

		if ports.clearSolo then
			if ports.soloActive and not ports.soloActive() then
				return true
			end

			local ok, failure = ports.clearSolo()
			card.note = if ok then "" else failure
			card.render()

			return ok
		end

		local apply = ports.soloAll
		if not apply then
			return false
		end

		local anySolo = false

		for _, emitter in eligible do
			if ports.soloState and ports.soloState(emitter) == "solo" then
				anySolo = true
			end
		end

		if not anySolo then
			return true
		end

		local ok, failure = apply(eligible, false)
		card.note = if ok then "" else failure
		card.render()

		return ok
	end
	card.clearSolo = clearSolo
end

return SoloButtons
