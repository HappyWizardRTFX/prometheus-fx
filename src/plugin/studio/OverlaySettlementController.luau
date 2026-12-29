--!strict
local Draft = require(script.Parent.Parent.ui.TextDraft)
local EditorSession = require(script.Parent.Parent.editor.EditorSession)

local Controller = {}

function Controller.new(options: {
	host: Instance,
	emission: () -> any,
	gradient: () -> any,
	inspector: any,
	session: () -> EditorSession.Session?,
	finishWheel: (boolean) -> (),
	finishInput: (boolean) -> (),
	settleSpawn: () -> boolean,
})
	local function settleCurves(fromEmission: boolean?, cancelCurve: boolean?): boolean
		if not fromEmission then
			local view = options.emission()
			if view then
				local draft = view.emissionDraft
				if draft.editing() or draft.retain() then
					if not draft.commit() then
						return false
					end

					view.emission:ReleaseFocus(false)
				end
			end
		end

		local gradient = options.gradient()
		if gradient and not gradient.commitDrafts() then
			return false
		end

		for _, field in options.inspector.fields do
			if (field.pending or field.box:IsFocused()) and not options.inspector.commitDraft(field) then
				return false
			end
		end

		-- The explicit drafts validate the latest text. The generic finish seals other previews.
		Draft.finishNumbers(options.host)
		local session = options.session()
		if session then
			if cancelCurve and session.operation and not session.ending then
				session:cancel()
			end

			session:settle()
			return session.operation == nil
		end

		return true
	end

	return {
		curves = settleCurves,

		all = function(settleSpawn: boolean, gesture: "Commit" | "CancelInput" | "CancelCurve"): boolean
			options.finishWheel(false)

			if settleSpawn and not options.settleSpawn() then
				return false
			end

			options.finishInput(gesture ~= "Commit")
			return settleCurves(nil, gesture == "CancelCurve")
		end,
	}
end

return Controller
