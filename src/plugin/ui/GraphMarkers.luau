--!strict
-- Exact presentation cache: curve mathematics and hit testing remain separate.
local Types = require(script.Parent.Parent.Shared.Types)
local Viewport = require(script.Parent.Viewport)
local Styles = require(script.Parent.GraphStyle)
local Presentation = require(script.Parent.GraphPresentation)
local Space = require(script.Parent.GraphSpace)
local Gui = require(script.Parent.Gui)

local Markers = {}

type Entry = { id: string, t: number, value: number, selected: boolean, hovered: boolean }

function Markers.new(frames: { Frame }, visuals: { Frame }, strokes: { UIStroke }, origin: Vector2?)
	local cache: { Entry } = {}
	local offset = origin or Vector2.zero
	local lastBounds: Viewport.Bounds? = nil
	local lastSize = Vector2.zero
	local lastStyle: Styles.Style? = nil
	local applied = 0
	local lastKeep: boolean? = nil

	return {
		render = function(
			keys: { Types.Key }?,
			bounds: Viewport.Bounds,
			size: Vector2,
			style: Styles.Style,
			selection: { [string]: boolean },
			hoveredId: string?,
			definition: Types.PropertyDefinition?
		)
			local keep = if definition then definition.keepInRange ~= false else nil
			local dirty = not Viewport.same(lastBounds, bounds)
				or lastSize ~= size
				or lastStyle ~= style
				or lastKeep ~= keep

			for i, frame in frames do
				local key = if keys then keys[i] else nil
				if not key then
					if frame.Visible then
						frame.Visible = false
					end

					cache[i] = nil
					continue
				end

				local selected, hovered = selection[key.id] == true, key.id == hoveredId
				local previous = cache[i]
				if
					not dirty
					and previous
					and previous.id == key.id
					and previous.t == key.t
					and previous.value == key.value
					and previous.selected == selected
					and previous.hovered == hovered
				then
					continue
				end

				local point = Presentation.keyPoint(bounds, size, key, selected, definition)
				local fill, transparency = Presentation.marker(style, selected, hovered)
				local paintChanged = visuals[i].BackgroundColor3 ~= fill
					or strokes[i].Transparency ~= transparency

				frame.Visible = Space.contains(point, size)
				frame.Position =
					UDim2.fromOffset(math.round(point.X + offset.X), math.round(point.Y + offset.Y))
				frame.Size = UDim2.fromOffset(style.radius * 2, style.radius * 2)
				frame.BackgroundColor3, visuals[i].BackgroundColor3 = fill, fill

				Gui.paint(
					strokes[i],
					"Color",
					if style.classic
						then style.selectedBorder or style.selected
						else Gui.tint(
							"selectedStroke",
							style.selected,
							{ { color = style.curve, minimum = 1.35 } },
							true
						)
				)

				strokes[i].Transparency = transparency
				strokes[i].Thickness = if style.classic then 0.8 else 1.5

				if paintChanged then
					Gui.invalidate(strokes[i], "Studio")
				end

				cache[i] =
					{ id = key.id, t = key.t, value = key.value, selected = selected, hovered = hovered }

				applied += 1
			end

			lastBounds, lastSize, lastStyle, lastKeep = table.clone(bounds), size, style, keep
		end,

		applied = function()
			return applied
		end,
	}
end

export type Controller = typeof(Markers.new({}, {}, {}))

return Markers
