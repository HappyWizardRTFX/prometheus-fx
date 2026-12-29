--!strict
-- Paints one property.
local Tint = require(script.Parent.Parent.Parent.editor.ThemeTint)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Painting = {}

-- Creates paint.
function Painting.create(registry: Context.Context)
	local rows = registry.rows
	local appearance = registry.appearance

	local function paint(object: Instance, property: string, value: Color3 | Context.ColorRef)
		if typeof(value) == "Color3" then
			local row = rows[object]
			local previous = (object :: any)[property]
			if
				(row and row[property])
				or (not registry.colors and registry.setting.preset ~= "Slate" and previous ~= value)
			then
				registry.dirty = true
			end

			if row then
				row[property] = nil
			end

			local color = value :: Color3
			if
				previous ~= color
				and not (appearance and appearance.ownsInk(object, property, color, previous))
			then
				Helpers.assign(object, property, color)
			end

			return
		end

		assert(
			property == "BackgroundColor3" or property == "Color" or property == "ScrollBarImageColor3",
			"Only neutral surfaces, strokes and scrollbars may be tinted"
		)

		local ref = value :: Context.ColorRef
		local row = rows[object] or {}
		local prior = row[property]
		if
			prior
			and prior.ref.themeToken == ref.themeToken
			and prior.ref.base == ref.base
			and prior.ref.authored == ref.authored
			and prior.accent == registry.accentKey
			and registry.sameGuards(prior.ref.guards, ref.guards)
			and (object :: any)[property] == prior.applied
		then
			return
		end

		local color, _, baseline = Tint.safe(
			ref.base,
			registry.setting,
			ref.guards
				or (
					if Helpers.isSeparatorRule(property, ref.themeToken)
						then Helpers.emptyGuards
						else Helpers.guards
				),
			registry.amount
		)

		if not (Helpers.allowed :: { [string]: boolean })[ref.themeToken] then
			color, baseline = ref.base, 0
		end

		if registry.colors then
			color, baseline = registry.surface(registry.colors, ref, property), 0
		end

		local mint = color

		color = registry.nativeControlColor(
			object,
			property,
			ref.themeToken,
			registry.rehue(color, ref.base, ref.themeToken),
			ref.guards
		)
		color = registry.accentContainerColor(object, property, ref.themeToken, color)

		row[property] =
			{ ref = ref, applied = color, mint = mint, baseline = baseline, accent = registry.accentKey }
		rows[object] = row
		Helpers.assign(object, property, color)

		if (registry.mode == "Studio" and property == "BackgroundColor3") or ref.themeToken == "onAccent" then
			registry.dirty = true
		end

		if not registry.colors and registry.setting.preset ~= "Slate" and property == "BackgroundColor3" then
			-- Strokes do not participate in layered text/background contrast.
			registry.dirty = true
		end
	end
	registry.paint = paint
end

return Painting
