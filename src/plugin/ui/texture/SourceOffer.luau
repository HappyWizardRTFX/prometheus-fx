--!strict
-- Offers the texture of a selected decal or image.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Gui = require(script.Parent.Parent.Gui)
local Context = require(script.Parent.Context)

local SourceOffer = {}

-- Creates the button that offers the texture.
function SourceOffer.create(editor: Context.Context)
	-- A texture-bearing object picked in Explorer is offered in one click while
	-- the emitter stays pinned. The port is abstract: { label, uri, apply }.
	local sourceOffer: { label: string, uri: string, apply: () -> boolean }? = nil
	local useSource = Gui.button(editor.canvas, "", {
		Name = "UseExplorerTexture",
		Position = UDim2.fromOffset(8, 8),
		Size = UDim2.new(1, -16, 0, 22),
		TextSize = 10,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Visible = false,
		ZIndex = 20,
	})
	editor.useSource = useSource
	Gui.corner(useSource, 5)

	editor.action(useSource, function()
		local offer = sourceOffer
		return offer ~= nil and offer.apply()
	end)

	do
		local registry = Registry.of(useSource)
		if registry then
			registry:exclude(useSource, "Use Explorer texture", "Helper")
		end
	end

	local function offerSource(offer: { label: string, uri: string, apply: () -> boolean }?)
		sourceOffer = offer
		useSource.Text = if offer then "Use texture from " .. offer.label else ""
		useSource.Visible = offer ~= nil
	end
	editor.offerSource = offerSource
end

return SourceOffer
