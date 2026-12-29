--!strict
-- Everything the parts of the Game Script installer share. Installer.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change later, and a copy kept in a
-- local variable would go stale.

local Context = {}

export type Node = { instance: Instance, signature: string, source: string, unsaved: boolean }

export type Nodes = { [string]: Node }

export type Original = {
	instance: Instance?,
	parent: Instance,
	name: string,
	detached: boolean,
	fingerprint: string,
	stamp: string,
}

export type Options = {
	bundle: ModuleScript,
	destination: Instance?,
	bootstrapParent: Instance?,
	starterPlayer: Instance?,
	before: (() -> boolean)?,
	changed: (() -> ())?,
	source: ((LuaSourceContainer) -> string)?,
	documentChanges: RBXScriptSignal?,
	stage: ((string) -> ())?,
}

-- What Installer.new received.
export type Ports = {
	options: Options,
}

export type Context = Ports & {
	-- Where the Game Script goes and what is there now.
	destination: Instance,
	starterPlayer: Instance?,
	currentBootstrap: () -> Instance?,
	observedBootstrap: Instance?,
	readSource: (instance: LuaSourceContainer) -> string,
	controller: any,
	connections: { RBXScriptConnection },
	watched: { RBXScriptConnection },
	root: Instance?,
	bootstrap: Instance?,
	legacyRoot: Instance?,
	legacyBoot: Instance?,
	expected: Nodes,
	expectedBoot: Nodes,
	expectedCompat: Nodes,
	bundleReady: boolean,
	expectedFingerprint: string,
	expectedBootFingerprint: string,
	expectedHash: string,
	expectedBootHash: string,
	expectedCompatFingerprint: string,
	expectedCompatHash: string,
	signature: string,
	unsaved: boolean,
	reviewRequired: boolean,
	pending: string?,
	pendingChanged: boolean,
	deniedInstallState: string?,

	-- The Game Script this plugin can install.
	changed: () -> (),
	wire: (nodes: Nodes) -> (),
	prepareBundle: () -> (),

	-- Compares the place with the bundle.
	refresh: (force: boolean?) -> string,
}

function Context.new(ports: Ports): Context
	-- The parts fill in the other fields in the order Installer.new calls them.
	return table.clone(ports) :: any
end

return Context
