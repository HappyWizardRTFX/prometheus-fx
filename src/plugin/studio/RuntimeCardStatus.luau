--!strict
local Card = {}
function Card.get(state: string, installed: number?, latest: number)
	local old = if installed ~= nil then "v" .. tostring(installed) else "unknown version"
	local current = "v" .. tostring(latest)
	local text, hint, icon, action = "", "", "Code", ""

	if state == "Current" then
		text, hint, icon, action =
			"Installed · " .. current .. " · up to date", "Nothing to update.", "Check", "Remove script"
	elseif state == "Outdated" then
		text, hint, icon, action =
			"Installed · " .. old .. " · " .. current .. " available",
			"The update adds fixes.",
			"Reset",
			"Update to " .. current
	elseif state == "Modified" then
		text, hint, icon, action =
			"Installed · " .. old .. " · edited in this place",
			"Your changes stay until you replace them.",
			"Code",
			"Review changes"
	elseif state == "Missing" then
		text, hint, icon, action =
			"Not in this place", "Effects with delays, bursts or repeats need it.", "Plus", "Add script"
	elseif state == "Incomplete" then
		text, hint, icon, action =
			"Installed · parts missing", "Restore the missing parts.", "Reset", "Repair"
	elseif state == "Permission" then
		text, hint, icon, action =
			"Script Injection required",
			"Enable Script Injection for Prometheus FX in Plugins → Manage Plugins.",
			"Code",
			"Try again"
	elseif state == "Newer" then
		text, hint, icon =
			"This place has " .. old .. " (newer than this plugin)",
			"The installed version stays in this place.",
			"Code"
	else
		text, hint, icon, action =
			"Another object uses the name PFX",
			"Inspect the object before making changes.",
			"Code",
			"Show object"
	end

	return { state = state, text = text, hint = hint, icon = icon, action = action }
end

return Card
