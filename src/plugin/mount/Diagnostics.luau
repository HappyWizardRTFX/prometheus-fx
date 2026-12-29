--!strict
-- Writes the state of the panel to attributes, for bug reports and tests.
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)
local Context = require(script.Parent.Context)

local Diagnostics = {}

-- Defines updateDiagnostics.
function Diagnostics.create(app: Context.Context)
	local input = app.input
	local graph = app.graph
	local preferenceStore = app.preferenceStore
	local settings = app.settings

	local function updateDiagnostics()
		local s = if app.groupMode and not app.groupEdit.open then nil else app.controller.session
		local artifact = if s then s.appliedArtifact or s.compiled else nil

		if settings.frame.Visible then
			settings.details.Text = ("%s %s (Build %s)"):format(Identity.name, Identity.version, app.buildId)
				.. "\nSettings: "
				.. (if not preferenceStore:canSave()
					then "unavailable; saved choices preserved"
					else if preferenceStore.busy or preferenceStore.pending
						then "saving / confirmation pending"
						else "ready")
				.. "\nGame script: "
				.. app.runtimeController:status()
				.. "\nPreview: "
				.. app.spawnPreview.controller.session.state
				.. "\n"
				.. (if s and s.appliedArtifact
					then "Applied native result: "
					else "Compiled author draft (not a native write): ")
				.. (if artifact and artifact.provisional
					then "Live preview / final accuracy pending"
					else if artifact
						then string.format(
							"%s / %d native keys\nError %.5g / tolerance %.5g\nWork %d",
							artifact.status,
							if artifact.points
								then #artifact.points
								else if artifact.colorPoints then #artifact.colorPoints else 0,
							artifact.error,
							artifact.tolerance,
							artifact.work
						)
						else "")
				.. (if artifact and artifact.stepTransitions
					then string.format(
						"\nContinuous error %.5g; step interval <= %.5g",
						artifact.continuousError or artifact.error,
						artifact.transitionWidth or 0
					)
					else "")
				.. "\n"
				.. (if s
					then s.message
					else if app.groupMode
						then app.groupSelection:title()
							.. ": "
							.. tostring(app.groupSelection.previewable)
							.. " previewable"
						else "No target")
				.. "\n"
				.. app.keyDiagnostics()
				.. "\n"
				.. settings.lastClose()
				.. "\nNumeric cursor: "
				.. (if input.cursor then input.cursor.status() else "Unavailable")
				.. "\nCross keys: "
				.. tostring(graph.crossing)
				.. "\nBackspace: Unsupported (use right-click on a key)"
				.. (
					if graph.geometry and graph.geometry.limited
						then "\nRendering simplified at point budget"
						else ""
				)
		end
	end
	app.updateDiagnostics = updateDiagnostics
end

return Diagnostics
