--!strict
local Context = require(script.Parent.runtimeinstaller.Context)
local State = require(script.Parent.runtimeinstaller.State)
local Bundle = require(script.Parent.runtimeinstaller.Bundle)
local Checking = require(script.Parent.runtimeinstaller.Checking)
local Describing = require(script.Parent.runtimeinstaller.Describing)
local Installing = require(script.Parent.runtimeinstaller.Installing)
local Removing = require(script.Parent.runtimeinstaller.Removing)
local Closing = require(script.Parent.runtimeinstaller.Closing)
local Watching = require(script.Parent.runtimeinstaller.Watching)
local Helpers = require(script.Parent.runtimeinstaller.Helpers)

local Installer = {}

type Nodes = Context.Nodes

export type Options = Context.Options

function Installer.new(options: Options)
	local installer = Context.new({
		options = options,
	})

	State.create(installer)
	Bundle.create(installer)
	Checking.create(installer)
	Describing.create(installer)
	Installing.createFinish(installer)
	Installing.create(installer)
	Installing.createActivate(installer)
	Removing.create(installer)
	Closing.create(installer)
	return Watching.create(installer)
end

Installer.isCompatibilityAlias = Helpers.isCompatibilityAlias

Installer.isLegacyBootstrap = Helpers.isLegacyBootstrap

return Installer
