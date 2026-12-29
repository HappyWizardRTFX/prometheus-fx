--!strict
-- GetSetting has no absence oracle or CAS. A cold first use requires three
-- clean nil reads; once data was observed, nil is unavailable, never empty.
local Http = game:GetService("HttpService")

local Read = {}
local seen = setmetatable({} :: { [any]: { [string]: boolean } }, { __mode = "k" })

function Read.copy(value: any): any
	return if value == nil then nil else Http:JSONDecode(Http:JSONEncode(value))
end

function Read.equalWith(a: any, b: any, scalarEqual: ((any, any) -> boolean)?): boolean
	if type(a) ~= type(b) then
		return false
	end

	if type(a) ~= "table" then
		return if scalarEqual then scalarEqual(a, b) else a == b
	end

	for k, value in a do
		if not Read.equalWith(value, b[k], scalarEqual) then
			return false
		end
	end

	for k in b do
		if a[k] == nil then
			return false
		end
	end

	return true
end

function Read.equal(a: any, b: any): boolean
	return Read.equalWith(a, b, nil)
end

function Read.get(
	port: Plugin,
	key: string,
	singleAttempt: boolean?,
	copyValue: ((any) -> any)?
): (boolean, any, boolean)
	local failed = false
	local attempts = if singleAttempt then 1 else 3
	for attempt = 1, attempts do
		local ok, value = pcall(port.GetSetting, port, key)
		if ok and value ~= nil then
			local keys = seen[port] or {}
			keys[key] = true
			seen[port] = keys

			local copied, result = pcall(function()
				local snapshot = (copyValue or Read.copy)(value)
				if not copyValue and not Read.equal(value, snapshot) then
					error("Setting cannot be copied without discarding data.")
				end

				return snapshot
			end)

			return copied, if copied then result else nil, false
		end

		failed = failed or not ok

		if attempt < attempts then
			task.wait(0.015)
		end
	end

	local coldNil = not failed and not (seen[port] and seen[port][key])

	-- A single cold nil can seed a provisional display. Writes still need
	-- the authoritative result from the full read.
	return not singleAttempt and coldNil, nil, singleAttempt == true and coldNil
end

return Read
