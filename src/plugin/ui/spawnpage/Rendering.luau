--!strict
-- Shows the emitter.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local GameScriptNeed = require(script.Parent.Parent.Parent.studio.GameScriptNeed)
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local PageContext = require(script.Parent.PageContext)

local Rendering = {}

-- Creates render.
function Rendering.create(page: PageContext.Context)
	local binding = page.binding
	local options = page.options
	local root = page.root
	local scroll = page.scroll
	local body = page.body
	local small = page.small
	local empty = page.empty
	local fields = page.fields
	local closePopovers = page.closePopovers
	local grouped = page.grouped
	local gameRow = page.gameRow
	local timeline = page.timeline
	local status = page.status
	local outside = page.outside
	local import = page.import
	local rateWarning = page.rateWarning

	page.render = function()
		if page.rendering or page.scope.destroyed then
			return
		end

		page.rendering = true

		if PanelScale.logicalSize(root).X <= 0 or PanelScale.logicalSize(root).Y <= 0 then
			page.header.root.Visible, scroll.Visible, small.Visible = false, false, true
			closePopovers()
			page.rendering = false

			return
		end

		if page.observedEpoch ~= binding.epoch then
			page.observedEpoch = binding.epoch
			closePopovers()

			if page.layout then
				page.layout.cancel()
			end

			page.footer.cancel()
		end

		if not page.mountLayout() then
			page.rendering = false
			return
		end

		page.renderCount += 1
		local target, config = binding.target, binding.config
		local extent = PanelScale.logicalSize(root)
		local compact = root:GetAttribute("PFXSmallLayout") == true
		local inset = if extent.X < 144 then 4 else 12
		local gutter = if compact then 6 elseif extent.X < 144 then 4 else 0
		local bodyOffset = -2 * inset - gutter

		page.header.root.Position = UDim2.fromOffset(inset, 8)
		page.header.root.Size = UDim2.new(1, -2 * inset, 0, page.header.root.Size.Y.Offset)
		body.Position = UDim2.fromOffset(inset, 8)
		body.Size = UDim2.new(1, bodyOffset, 0, 0)

		local whole, plain = grouped() and options.canPreview ~= nil, not binding.controlled and not grouped()
		local previewable, reason = false, nil :: string?

		if whole or (plain and target) then
			previewable, reason = page.preview()
		end

		page.header.render({
			hasTarget = target ~= nil,
			parentLabel = if grouped() then "selection" else binding:groupLabel(),
			grouped = grouped(),
			title = if target then target.Name else "Emitter",
			native = plain and not previewable,
			hasTracks = if whole
				then previewable
				else config ~= nil and (config.stream ~= nil or #config.bursts > 0),
			previewable = whole or (target ~= nil and target:IsDescendantOf(workspace)),
			reason = reason,
			readOnly = binding.readOnly,
			gameCodeOpen = page.popup.frame.Visible,
			replay = if options.replaying then options.replaying() else options.live(),
			emitting = options.emitting ~= nil and options.emitting(),
			playing = options.playing ~= nil and options.playing(),
			stoppable = options.canStop ~= nil and options.canStop(),
		})

		local headerHeight = page.header.root.Size.Y.Offset
		local usable = extent.X >= 88 and (compact or extent.Y >= headerHeight + 36)
		page.header.root.Visible, scroll.Visible, small.Visible = usable, usable, not usable
		page.header.root.Parent = if compact then scroll else root
		body.Position = UDim2.fromOffset(inset, if compact then headerHeight + 14 else 8)
		scroll.Position = UDim2.fromOffset(0, if compact then 0 else headerHeight + 14)
		scroll.Size = UDim2.new(1, 0, 0, math.max(0, extent.Y - scroll.Position.Y.Offset))

		local y = 0
		local order = 0
		local function place(object: GuiObject, height: number, visible: boolean)
			order += 1
			object.LayoutOrder = order
			object.Visible = visible

			if visible then
				y += height + 6
			end
		end

		local function placeBanner(
			entry: { root: Frame, label: TextLabel, button: TextButton },
			visible: boolean
		)
			local stacked = extent.X < 180
			local height = if stacked then 54 else 28
			entry.root.Size = UDim2.new(1, 0, 0, height)
			entry.label.Size = UDim2.new(1, if stacked then -16 else -94, 0, if stacked then 24 else height)
			entry.button.Position = if stacked then UDim2.fromOffset(4, 26) else UDim2.new(1, -82, 0, 2)
			entry.button.Size = if stacked then UDim2.new(1, -8, 0, 24) else UDim2.fromOffset(78, 24)

			place(entry.root, height, visible)
		end

		placeBanner(outside, target ~= nil and not target:IsDescendantOf(workspace))
		place(page.recovery, page.recoveryHeight(), not grouped() and binding.recovery ~= nil)
		outside.button.Active = target ~= nil

		local importHint = if not grouped() and options.importHint then options.importHint() else nil
		placeBanner(import, importHint ~= nil)
		import.button.Text = if binding.importDraft then "Confirm" else "Import"
		import.button.Active = importHint ~= nil and not binding.readOnly

		placeBanner(
			rateWarning,
			not grouped()
				and binding.controlled
				and binding.nativeRate > 0
				and target ~= nil
				and not target:HasTag(Schema.durationTag)
		)

		rateWarning.label.Text = "Native Rate " .. Gui.number(binding.nativeRate) .. " also emits."
		rateWarning.button.Active = not binding.readOnly
		timeline.root.Visible = target ~= nil and options.timeline()
		if timeline.root.Visible then
			timeline.render()
		end

		place(timeline.root, timeline.height(), timeline.root.Visible)
		local height = page.layout.render()

		for i = #fields - 1, #page.layout.rows do
			table.insert(fields, page.layout.rows[i].fields.value)
		end

		place(page.layout.root, height, target ~= nil)
		height = page.footer.render()
		place(page.footer.root, height, page.footer.root.Visible and target ~= nil)

		local message = binding.message

		if binding.readOnly then
			message = if binding.issues[1] then binding.issues[1].message else message
		elseif not binding.recovery and #binding.issues > 0 then
			local notices = {}

			for _, issue in binding.issues do
				table.insert(notices, issue.message)
			end

			message ..= (if message == "" then "" else " ") .. table.concat(notices, " ")
		end

		status.Text = message
		local needsScript, portableCount, portableDuration = GameScriptNeed.read(target)
		local state = if needsScript and options.runtimeState then options.runtimeState() else "Missing"
		local needsAction = not grouped()
			and target ~= nil
			and needsScript
			and portableCount == nil
			and state ~= "Current"
			and state ~= "Newer"

		local showGroupPlay = grouped() and options.groupAutoPlayDiffers and options.groupAutoPlayDiffers()
		local showGameRow = needsAction or showGroupPlay == true
		local gameHeight = gameRow.render(
			if target then target.ClassName else "",
			binding.controlled,
			portableCount,
			state,
			binding.readOnly,
			options.autoAdded and options.autoAdded(),
			showGameRow,
			portableDuration,
			if showGroupPlay then binding.autoPlay else nil
		)
		place(gameRow.root, gameHeight, showGameRow)

		local showEmpty = usable and target == nil and not grouped()
		local showStatus = message ~= "" and not (showEmpty and message == "Select an emitter.")
		place(status, 28, showStatus)

		local overlay = math.max(0, (root:GetAttribute("BottomOverlayHeight") :: number?) or 0)
		empty.Visible = showEmpty

		if showEmpty then
			if not page.wasEmpty then
				scroll.CanvasPosition = Vector2.zero
			end

			local topY = body.Position.Y.Offset + y
			local emptyHeight = math.max(96, PanelScale.logicalSize(scroll).Y - topY - 12 - overlay)
			empty.Position = UDim2.fromOffset(inset, topY)
			empty.Size = UDim2.new(1, bodyOffset, 0, emptyHeight)
			scroll.CanvasSize = UDim2.fromOffset(0, topY + emptyHeight + 8 + overlay)
		else
			scroll.CanvasSize = UDim2.fromOffset(0, y + 8 + overlay)
		end

		page.wasEmpty = showEmpty
		page.popup.render()
		page.paintTimer()
		page.clipFields()
		page.rendering = false
	end
end

return Rendering
