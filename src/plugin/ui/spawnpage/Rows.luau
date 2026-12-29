--!strict
-- The rows of the page and the messages above them.
local Gui = require(script.Parent.Parent.Gui)
local Action = require(script.Parent.Parent.ActionLease)
local Footer = require(script.Parent.Parent.EmitterFooter)
local Strip = require(script.Parent.Parent.TimelineStrip)
local T = require(script.Parent.Parent.DesignTokens).colors
local PageContext = require(script.Parent.PageContext)

local Rows = {}

-- Creates the rows.
function Rows.create(page: PageContext.Context)
	local scope = page.scope
	local input = page.input
	local binding = page.binding
	local options = page.options
	local body = page.body
	local settle = page.settle
	local changed = page.changed

	page.timeline = Strip.new(body, scope, binding, options.hint, input)

	local function rowHeight(): number
		return math.round(30 * 1.25)
	end
	page.rowHeight = rowHeight

	page.footer = Footer.new(body, scope, input, binding, changed, settle, rowHeight)

	page.status = Gui.label(body, {
		Name = "Status",
		Text = "",
		Size = UDim2.new(1, 0, 0, 28),
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextMinimum = 3,
	})

	local function banner(name: string, text: string, caption: string, run: () -> ())
		local frame = Gui.frame(body, {
			Name = name,
			Size = UDim2.new(1, 0, 0, 28),
			BackgroundColor3 = Gui.tint("insetField", T.insetField),
		})
		Gui.corner(frame, 5)

		local label = Gui.label(frame, {
			Name = "Copy",
			Text = text,
			Position = UDim2.fromOffset(8, 0),
			Size = UDim2.new(1, -94, 1, 0),
			TextSize = 10,
		})

		local button = Gui.button(frame, caption, {
			Name = "Action",
			Position = UDim2.new(1, -82, 0, 2),
			Size = UDim2.fromOffset(78, 24),
			TextSize = 10,
		})

		local action = Action.bind(button, scope, input, page.context, function()
			return page.generation
		end, function()
			return settle()
		end, function()
			run()
			changed()
			return true
		end)

		return { root = frame, label = label, button = button, action = action }
	end

	page.outside =
		banner("OutsideWorkspace", "Place a copy in Workspace to preview", "Place copy", options.placeCopy)

	page.import = banner("Import", "Emit attributes found", "Import", function()
		if options.import then
			options.import()
		end
	end)

	page.rateWarning = banner("NativeRate", "", "Adopt rate", function()
		binding:adoptNativeRate()
	end)
end

return Rows
