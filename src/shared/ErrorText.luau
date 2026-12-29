--!strict

local ErrorText = {}

local scriptRoots: { [string]: boolean } = {
	CoreGui = true,
	CorePackages = true,
	Main = true,
	Players = true,
	PrometheusFX = true,
	ReplicatedFirst = true,
	ReplicatedStorage = true,
	RobloxRTFX = true,
	ServerScriptService = true,
	ServerStorage = true,
	StarterGui = true,
	StarterPlayer = true,
	Workspace = true,
}

local uriSchemes: { [string]: boolean } = {
	http = true,
	https = true,
	rbxasset = true,
	rbxassetid = true,
	rbxtemp = true,
}

local function messageStart(text: string): number?
	local quoted = text:match('^%[string "[^"\r\n]*"%]:%d+: ()')
	if quoted then
		return quoted
	end

	local pluginPath, pluginStart = text:match("^([%w_. %-]+):%d+: ()")
	if pluginPath and not pluginPath:find("..", 1, true) and pluginPath:sub(-1) ~= "." then
		local remainder = pluginPath:match("^cloud_%d+%.(.+)$")
			or pluginPath:match("^user_[%w_%-]+%.rbxm%.(.+)$")
		if remainder and remainder:find("[%w_]") then
			return pluginStart
		end
	end

	local chunk, start = text:match("^([%a_][%w_.]*):%d+: ()")
	if
		not chunk
		or chunk:sub(-1) == "."
		or chunk:find("..", 1, true)
		or chunk:match("^[A-Z]$")
		or uriSchemes[chunk:lower()]
	then
		return nil
	end

	-- Dotted tokens outside Studio's script roots may be file names carried by the error.
	local root = chunk:match("^([%w_]+)%.")
	if root and not scriptRoots[root] then
		return nil
	end

	return start
end

function ErrorText.clean(err: any): string
	local original = tostring(err)
	local text = original

	for _ = 1, 4 do
		local start = messageStart(text)
		if not start then
			break
		end

		text = text:sub(start)
	end

	return if text:find("%S") then text else original
end

return table.freeze(ErrorText)
