--!strict
-- Builds the fields of the current mode.
local Scope = require(script.Parent.Parent.Scope)
local Cards = require(script.Parent.Parent.EmitterCards)
local Stack = require(script.Parent.Parent.EmitterStack)
local PageContext = require(script.Parent.PageContext)

local FieldLayouts = {}

-- Creates mountLayout.
function FieldLayouts.create(page: PageContext.Context)
	local input = page.input
	local binding = page.binding
	local options = page.options
	local body = page.body
	local layouts = page.layouts
	local controls = page.controls
	local fields = page.fields

	local function mountLayout(): boolean
		local kind = if options.layout() == "Stack" then "Stack" else "Cards"
		if page.currentLayout == kind then
			return true
		end

		if page.layout and not page.settle() then
			return false
		end

		if page.layout then
			page.layout.cancel()
			page.layout.root:SetAttribute(
				"PFXActionRevision",
				(page.layout.root:GetAttribute("PFXActionRevision") :: number) + 1
			)

			page.layout.root.Visible = false
		end

		local cached = layouts[kind]
		if not cached then
			local layoutScope = Scope.new()
			local function hint(button: TextButton, text: string)
				options.hint(button, text, layoutScope)
			end

			local layoutOptions = { hint = hint, changed = page.changed, rowHeight = page.rowHeight }
			local mounted = if kind == "Stack"
				then Stack.new(body, layoutScope, input, binding, layoutOptions)
				else Cards.new(body, layoutScope, input, binding, layoutOptions)
			layoutScope:own(mounted.root)
			cached = { scope = layoutScope, view = mounted }

			layouts[kind] = cached
		end

		page.layout, page.currentLayout = cached.view, kind
		page.layout.root:SetAttribute(
			"PFXActionRevision",
			(page.layout.root:GetAttribute("PFXActionRevision") :: number) + 1
		)

		page.layout.root.Visible = true
		page.layout.prepareRows()
		table.clear(fields)
		table.insert(fields, page.layout.life)
		table.insert(fields, page.layout.stream.fields.value)

		for _, row in page.layout.streams do
			table.insert(fields, row.fields.value)
		end

		for _, row in page.layout.rows do
			table.insert(fields, row.fields.value)
		end

		controls.lifetime, controls.rate, controls.addBurst =
			page.layout.life, page.layout.stream.fields.value, page.layout.addBurst

		return true
	end
	page.mountLayout = mountLayout
end

return FieldLayouts
