--!strict
-- Places the fields and the stops.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local RampResize = require(script.Parent.Parent.ColorRampResize)
local Context = require(script.Parent.Context)

local Placement = {}

-- Creates the functions that place everything.
function Placement.create(editor: Context.Context)
	local input = editor.input
	local root = editor.root
	local ramp = editor.ramp
	local stopLayer = editor.stopLayer
	local time = editor.time
	local hex = editor.hex
	local timeLabel = editor.timeLabel
	local colorLabel = editor.colorLabel
	local swatch = editor.swatch
	local stopTitle = editor.stopTitle
	local selectedHint = editor.selectedHint
	local shelf = editor.shelf

	local laidOutWidth, laidOutY = -1, -1

	local function fitInspector()
		local width = PanelScale.logicalSize(root).X
		if width == laidOutWidth and editor.inspectorTop == laidOutY then
			return
		end

		laidOutWidth, laidOutY = width, editor.inspectorTop
		selectedHint.Position = UDim2.fromOffset(12, editor.inspectorTop + 8)
		selectedHint.TextWrapped = true

		local stacked = width < 250
		local timeY = editor.inspectorTop + (if stacked then 17 else 0)
		local colorY = editor.inspectorTop + (if stacked then 64 else 28)
		local left = if stacked then 12 else 50

		timeLabel.Position, colorLabel.Position =
			UDim2.fromOffset(12, editor.inspectorTop),
			UDim2.fromOffset(12, if stacked then colorY - 17 else colorY)

		timeLabel.Size, colorLabel.Size =
			UDim2.fromOffset(26, if stacked then 16 else 26), UDim2.fromOffset(28, if stacked then 16 else 26)

		time.Position, time.Size =
			UDim2.fromOffset(left, timeY),
			UDim2.fromOffset(math.max(1, math.min(116, width - (if stacked then 52 else 130))), 26)

		stopTitle.Position = if stacked
			then UDim2.new(1, -45, 0, editor.inspectorTop - 5)
			else UDim2.fromOffset(174, editor.inspectorTop)
		stopTitle.Size = UDim2.fromOffset(if stacked then 33 else 36, 26)
		stopTitle.TextXAlignment = if stacked then Enum.TextXAlignment.Right else Enum.TextXAlignment.Left
		editor.remove.Position = UDim2.new(1, -38, 0, timeY)

		local swatchWidth = if stacked then math.max(1, width - 24) else 146
		local chipWidth = math.clamp(math.floor(swatchWidth * 0.42), 1, 60)
		swatch.Position, swatch.Size = UDim2.fromOffset(left, colorY), UDim2.fromOffset(swatchWidth, 26)
		editor.chip.Size = UDim2.fromOffset(chipWidth, 20)

		hex.Position, hex.Size =
			UDim2.fromOffset(chipWidth + 10, 0),
			UDim2.fromOffset(math.max(1, swatchWidth - chipWidth - 14), 26)

		local shelfTop = colorY + 28
		shelf.root.Position, shelf.root.Size = UDim2.fromOffset(0, shelfTop), UDim2.new(1, 0, 1, -shelfTop)
	end
	editor.fitInspector = fitInspector

	local function renderStops(keys: { Types.Key }, session: Session.Session, width: number?)
		editor.stopStrip.render(
			keys,
			editor.markers,
			session.selection,
			session.activeId,
			input.active and (input.activeSurface == stopLayer or input.activeSurface == root),
			session,
			width
		)
	end
	editor.renderStops = renderStops

	editor.rampLayout = RampResize.new(
		root,
		ramp,
		editor.overlay,
		editor.scope,
		input,
		function(rect, custom, fromGesture)
			local bottom = rect.y + rect.height
			local positioned = if custom
				then UDim2.fromOffset(rect.x + rect.width / 2, rect.y)
				else editor.defaultPosition

			local extent = if custom then UDim2.fromOffset(rect.width, rect.height) else editor.defaultSize
			if ramp.Position ~= positioned or ramp.Size ~= extent then
				ramp.Position, ramp.Size = positioned, extent
				editor.stopTop, editor.inspectorTop = bottom, bottom + 31
				stopLayer.Position = if custom
					then UDim2.fromOffset(rect.x + rect.width / 2, editor.stopTop)
					else UDim2.new(0.5, 0, 0, editor.stopTop)

				stopLayer.Size = if custom
					then UDim2.fromOffset(rect.width + 20, 26)
					else UDim2.new(1, 20 - 2 * editor.rampInset, 0, 26)

				for i, label in editor.timeLabels do
					local t = (i - 1) / 10
					label.Position = if custom
						then UDim2.fromOffset(rect.x + rect.width * t, rect.y - 19)
						else editor.defaultTick(t)
				end

				local extra = math.max(0, bottom - editor.defaultBottom)
				if editor.contentExtra ~= extra then
					editor.contentExtra = extra
					editor.fitColor()
				end

				fitInspector()
			end

			local source, session = editor.paintedSource, editor.renderedSession
			if fromGesture and source and source.kind == "ColorGradient" and session then
				renderStops(source.channels.r.keys, session, if custom then extent.X.Offset else rect.width)
			end
		end,
		editor.rampPort
	)
end

return Placement
