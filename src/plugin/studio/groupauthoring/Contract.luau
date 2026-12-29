--!strict
-- What editing one property of several emitters holds and can do.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local ColorLighting = require(script.Parent.Parent.ColorLighting)
local Temporary = require(script.Parent.Parent.TemporaryPreview)

export type Member = {
	emitter: ParticleEmitter,
	parent: Instance?,
	label: string,
	blocked: string?,
	native: any,
	nativeDetails: string?,
	details: { [string]: string }?,
	burstCount: number?,
	streamCount: number?,
	controlled: boolean?,
	metadata: string?,
	source: Types.ValueSource?,
	lighting: ColorLighting.Controller?,
	exposure: Session.Exposure?,
	-- Comparison memo: valid while both this entry and the compared primary entry are reused.
	comparedWith: Member?,
	differs: boolean?,
}

export type Roster = {
	size: number,
	eligible: { Member },
	skipped: { Member },
	primary: ParticleEmitter?,
	target: ParticleEmitter?,
	differences: { Member },
	nativeCount: number,
	lead: Member?,
	entries: { [ParticleEmitter]: Member },
	reads: number,
}

export type Watcher = {
	add: (ParticleEmitter) -> (),
	remove: (ParticleEmitter) -> (),
	stop: () -> (),
}

export type CurvePorts = {
	current: () -> boolean,
	capture: () -> Roster,
	preview: (ParticleEmitter) -> boolean,
	started: () -> (),
	released: () -> (),
}

export type Operation = {
	handle: string,
	label: string,
	roster: Roster,
	current: Session.Snapshot,
	value: NumberSequence?,
	artifact: Types.CompiledArtifact?,
	previewArtifacts: { [ParticleEmitter]: Types.CompiledArtifact },
	previewMembers: { Member },
	copies: { [ParticleEmitter]: ParticleEmitter },
	owned: Temporary.Owned,
	nextEmit: number,
	skipped: { string },
	primarySkipped: boolean?,
}

return nil
