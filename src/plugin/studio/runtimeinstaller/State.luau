--!strict
-- Where the Game Script goes and what is there now.
local Editors = game:GetService("ScriptEditorService")
local Context = require(script.Parent.Context)

local State = {}

-- Finds the folders and sets the starting state.
function State.create(installer: Context.Context)
	local options = installer.options

	installer.destination = options.destination or game:GetService("ReplicatedStorage")
	local starterPlayer = if options.bootstrapParent
		then nil
		else (options.starterPlayer or game:GetService("StarterPlayer"))
	installer.starterPlayer = starterPlayer

	local function currentBootstrap(): Instance?
		return options.bootstrapParent
			or (if starterPlayer then starterPlayer:FindFirstChild("StarterPlayerScripts") else nil)
	end
	installer.currentBootstrap = currentBootstrap

	installer.observedBootstrap = nil
	installer.readSource = options.source
		or function(instance: LuaSourceContainer): string
			return Editors:GetEditorSource(instance)
		end

	installer.controller = {
		state = "Missing",
		message = "",
		review = false,
		diff = "",
		dirty = true,
		closed = false,
		confirmUntil = 0,
		-- The object that blocks setup in the Conflict state (shown/selected by the panel).
		conflict = nil :: Instance?,
	}

	installer.connections = {}
	installer.watched = {}
	installer.root = nil
	installer.bootstrap = nil
	installer.legacyRoot = nil
	installer.legacyBoot = nil
	installer.expected = {}
	installer.expectedBoot = {}
	installer.expectedCompat = {}
	installer.bundleReady = false

	installer.expectedFingerprint, installer.expectedBootFingerprint = "", ""
	installer.expectedHash, installer.expectedBootHash = "", ""
	installer.expectedCompatFingerprint, installer.expectedCompatHash = "", ""
	installer.signature = ""
	installer.unsaved = false
	installer.reviewRequired = false
	installer.pending = nil
	installer.pendingChanged = false
	installer.deniedInstallState = nil
end

return State
