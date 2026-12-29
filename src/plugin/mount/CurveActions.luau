--!strict
-- Snap, normalize, range limits and the actions behind keyboard shortcuts.
local Types = require(script.Parent.Parent.Shared.Types)
local ValueRange = require(script.Parent.Parent.Shared.ValueRange)
local Gui = require(script.Parent.Parent.ui.Gui)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local Tokens = require(script.Parent.Parent.ui.DesignTokens)
local Context = require(script.Parent.Context)

local CurveActions = {}

-- Snap, normalize, and which actions the current page allows.
function CurveActions.create(app: Context.Context)
	local preferences = app.preferences
	local input = app.input
	local controller = app.controller

	local function setSnap(value: boolean)
		app.snap.close()
		local previous = preferences.snap
		preferences.snap = value

		if not app.savePreferences("Snap") then
			preferences.snap = previous
			app.projectPreferences(nil)
		end

		app.render()
	end
	app.setSnap = setSnap

	local NormalizePolicy = require(script.Parent.Parent.editor.NormalizePolicy)

	local normalizeCache: any = nil
	local function normalizeStatus(): NormalizePolicy.State
		local s = controller.session
		if not s then
			return { enabled = false, reason = "Select an emitter first." }
		end

		if not s:isEditable() or s.operation then
			return { enabled = false, reason = "Normalize requires an editable, settled curve." }
		end

		local key = normalizeCache
		if
			key
			and key.source == s.document.source
			and key.definition == s.definition
			and key.revision == s.revision
			and key.keep == s.definition.keepInRange
		then
			return key.state
		end

		local state = NormalizePolicy.read(s.document.source, s.definition)
		normalizeCache = {
			source = s.document.source,
			definition = s.definition,
			revision = s.revision,
			keep = s.definition.keepInRange,
			state = state,
		}

		return state
	end
	app.normalizeStatus = normalizeStatus

	local function normalize()
		input:finish(true)
		local s = controller.session
		if not s then
			return
		end

		if s.ending then
			s:settle()
		end

		s:observe()
		local state = normalizeStatus()
		if not state.enabled then
			s.message = state.reason
			s:emit()
			return
		end

		app.pendingNormalize =
			app.perform({ kind = "Normalize", value = state.factor, offset = state.offset })
	end
	app.normalize = normalize

	local function actionAllowed(name: string): boolean
		if name == "TogglePaths" then
			return not input:modalBlocked()
		end

		if name == "EmitSelection" or name == "PlayEmitter" or name == "StopPreview" then
			return true
		end

		if app.groupMode and not app.groupEdit.open then
			return not input:modalBlocked() and (name == "SoloGlobal" or name == "RestoreEmitters")
		end

		if app.module == "Emitter" then
			return not input:modalBlocked()
				and (name == "PlayEmitter" or name == "SoloGlobal" or name == "RestoreEmitters")
		end

		return not input:modalBlocked()
			and (
				app.module ~= "Texture"
				or name == "FitAll"
				or name == "FitSelection"
				or name == "SoloGlobal"
				or name == "RestoreEmitters"
			)
	end
	app.actionAllowed = actionAllowed
end

-- Runs an action by its name, for shortcuts and buttons.
function CurveActions.createDispatch(app: Context.Context)
	local preferences = app.preferences
	local colorContext = app.colorContext
	local input = app.input
	local graph = app.graph
	local controller = app.controller
	local perform = app.perform

	app.dispatch = function(name: string)
		if name == "OpenQuickMenu" then
			return
		end

		if name == "EmitSelection" or name == "PlayEmitter" or name == "StopPreview" then
			app.triggerPreview(if name == "PlayEmitter" then "EmitSelection" else name, "Local")
			return
		end

		if not app.actionAllowed(name) then
			return
		end

		if colorContext.gradient and colorContext.gradient.picker.frame.Visible then
			return
		end

		app.wheel.finish(false)

		if name == "TogglePaths" then
			app.togglePaths()
			return
		end

		if name == "SoloGlobal" or name == "RestoreEmitters" then
			app.keyboardIsolation(name)
			return
		end

		if app.module == "Emitter" then
			return
		end

		if app.module == "Texture" then
			if app.textureEditor and (name == "FitSelection" or name == "FitAll") then
				input:finish(true)
				app.textureEditor.fit()
			end

			return
		end

		if
			app.definition.valueEditor == "ColorGradient"
			and (
				name == "Auto"
				or name == "Break"
				or name == "Linear"
				or name == "Constant"
				or name == "Weighted"
			)
		then
			return
		end

		if name == "FitAll" or name == "FitSelection" then
			input:finish(true)
			local viewSession = graph.session
			local before = table.clone(graph.bounds)

			graph:fit(name == "FitSelection")
			local after = table.clone(graph.bounds)
			if
				viewSession
				and (
					before.left ~= after.left
					or before.right ~= after.right
					or before.bottom ~= after.bottom
					or before.top ~= after.top
				)
			then
				local function restore(bounds: typeof(before)): boolean
					graph.bounds = table.clone(bounds)
					graph.gridDirty = true
					graph:render()

					return true
				end

				app.uiHistory.record(if name == "FitAll" then "Fit all" else "Fit selection", function()
					return restore(before)
				end, function()
					return restore(after)
				end, function()
					return graph.session == viewSession and app.module == "Curves"
				end)
			end
		elseif name == "Normalize" then
			app.normalize()
		elseif name == "Weighted" then
			local s = controller.session
			if s and next(s.selection) then
				local ids = table.clone(s.selection)
				local revision = s.revision
				if
					perform({ kind = "Weighted", ids = ids })
					and s.revision ~= revision
					and preferences.modeFeedback
				then
					graph.pendingPulse = { owner = s, documentId = s.document.id, ids = ids }
				end
			end
		else
			local s = controller.session
			if s and next(s.selection) then
				local ids = table.clone(s.selection)
				local revision = s.revision

				if
					perform({ kind = "Mode", mode = if name == "Auto" then "Smooth" else name, ids = ids })
					and s.revision ~= revision
					and preferences.modeFeedback
				then
					graph.pendingPulse = { owner = s, documentId = s.document.id, ids = ids }
				end
			end
		end
	end
end

-- Keeps keys in range and shows a notice about keys outside it.
function CurveActions.createRangeNotice(app: Context.Context)
	local preferences = app.preferences
	local view = app.view
	local controller = app.controller

	local function applyRange(enabled: boolean, move: boolean?): boolean
		app.wheel.finish(false)
		app.input:finish(true)
		local s = controller.session
		if s and s.definition.valueType == "Scalar" and s.definition.id ~= Definitions.Brightness.id then
			local moved = if move then ValueRange.moveKeys(s.document, s.definition) else nil
			if not s:setKeepInRange(enabled, moved) then
				return false
			end

			s:settle()

			if s.operation then
				return false
			end
		end

		preferences.keepInRange = enabled
		app.savePreferences("Keep in range")
		app.render()

		return true
	end
	app.applyRange = applyRange

	local rangeNotice = Gui.frame(view.noticeHost, {
		Name = "RangeNotice",
		Visible = false,
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		ZIndex = 65,
	})
	app.rangeNotice = rangeNotice
	Gui.corner(rangeNotice, 5)
	Gui.stroke(rangeNotice, Tokens.colors.chipOkStroke)

	local rangeText = Gui.label(rangeNotice, {
		Name = "Message",
		Size = UDim2.new(1, -112, 1, 0),
		Text = "",
		TextSize = 11,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = Tokens.colors.tooltipText,
		ZIndex = 66,
	})
	app.rangeText = rangeText

	local rangeMove = Gui.button(rangeNotice, "Move to limit", {
		Name = "MoveToLimit",
		Position = UDim2.new(1, -108, 0, 2),
		Size = UDim2.fromOffset(104, 20),
		TextSize = 11,
		BackgroundColor3 = Gui.tint("selection", Tokens.colors.chipOkBg),
		TextColor3 = Tokens.colors.chipOkText,
		ZIndex = 66,
	})
	app.rangeMove = rangeMove

	local function moveRange(): boolean
		local s = controller.session

		return s ~= nil
			and s:isEditable()
			and ValueRange.outsideKeys(s.document, s.definition) > 0
			and applyRange(true, true)
	end
	app.moveRange = moveRange

	app.scope:track(rangeMove.Activated:Connect(moveRange))
	local noticeSource: Types.ValueSource? = nil
	local noticeDefinition: Types.PropertyDefinition? = nil
	local noticeCount = 0
	local function renderRangeNotice()
		local s = controller.session
		if s and s.definition.valueType == "Scalar" and preferences.keepInRange then
			if noticeSource ~= s.document.source or noticeDefinition ~= s.definition then
				noticeSource, noticeDefinition = s.document.source, s.definition
				noticeCount = ValueRange.outsideKeys(s.document, s.definition)
			end
		else
			noticeSource, noticeDefinition, noticeCount = nil, nil, 0
		end

		local visible = noticeCount > 0 and s ~= nil and not s.readonly
		view.root:SetAttribute("CurveRangeNotice", visible)
		local toast = view.noticeHost:FindFirstChild("CurveRowToast") :: Frame?
		rangeNotice.Visible = visible and not (toast and toast.Visible)

		rangeText.Text = tostring(noticeCount)
			.. (if noticeCount == 1 then " key is outside the range." else " keys are outside the range.")
		rangeText:SetAttribute("Hint", rangeText.Text)
	end
	app.renderRangeNotice = renderRangeNotice
end

return CurveActions
