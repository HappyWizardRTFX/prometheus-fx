--!strict
local Types = require(script.Parent.Parent.Types)
local Native = require(script.Parent.NativeNumberSequence)
local Preview = require(script.Parent.NativePreview)
local Color = require(script.Parent.NativeColorSequence)
local Scratch = require(script.Parent.PreviewScratch)

local BackendCompiler = {}

export type PreviewWorkspace = Scratch.Workspace

BackendCompiler.newPreviewWorkspace = Scratch.new
BackendCompiler.clearPreviewWorkspace = Scratch.clear

function BackendCompiler.preview(
	doc: Types.Document,
	definition: Types.PropertyDefinition,
	revision: number,
	workspace: Scratch.Workspace?
): Types.CompiledArtifact?
	if definition.backends[1] == "NativeColorSequence" then
		return Color.compile(doc, definition, revision)
	end

	if
		definition.backends[1] == "NativeNumberSequence"
		and (
			doc.source.kind == "NativeEnvelope"
			or doc.source.kind == "Curve"
			or doc.source.kind == "Constant"
		)
	then
		return Preview.compile(doc, definition, revision, workspace)
	end

	return nil
end

function BackendCompiler.compile(
	doc: Types.Document,
	definition: Types.PropertyDefinition,
	backend: string,
	revision: number,
	checkpoint: (() -> ())?
): Types.CompiledArtifact
	if backend == "NativeColorSequence" and table.find(definition.backends, backend) then
		return Color.compile(doc, definition, revision)
	end

	if backend == "NativeNumberSequence" and table.find(definition.backends, backend) then
		return Native.compile(doc, definition, revision, checkpoint)
	end

	return {
		status = "Unsupported",
		backend = backend,
		revision = revision,
		points = nil,
		error = 0,
		tolerance = 0,
		randomnessChanged = false,
		requiresAcceptance = false,
		diagnostics = { "Unsupported backend: " .. backend },
		work = 0,
	}
end

return BackendCompiler
