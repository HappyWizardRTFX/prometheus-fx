--!strict
-- Builds the parts of the graph and connects them.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Contract = require(script.Parent.Contract)
local Gui = require(script.Parent.Parent.Gui)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Helpers = require(script.Parent.Helpers)
local Styles = require(script.Parent.Parent.GraphStyle)
local HandleTips = require(script.Parent.Parent.HandleTips)
local EnvelopeWhisker = require(script.Parent.Parent.EnvelopeWhisker)

local Building = {}

-- Creates the canvas, the plot in it and the mark for a point outside the visible part.
function Building.frames(parent: Frame)
	local root = Gui.frame(parent, { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
	local canvas = Gui.frame(root, {
		Name = "Canvas",
		BackgroundColor3 = Styles.A.canvas,
		Active = true,
		ClipsDescendants = true,
		Position = UDim2.fromOffset(34, Helpers.canvasTop),
		Size = UDim2.fromOffset(0, 0),
	})
	Gui.stroke(canvas, Gui.tint("border", Gui.colors.border))

	canvas:SetAttribute("PFXWheelOwner", "Graph")
	canvas:SetAttribute("PFXGraphCanvas", true)

	local plot = Gui.frame(canvas, {
		Name = "Plot",
		Position = UDim2.fromOffset(8, 8),
		Size = UDim2.new(1, -16, 1, -16),
		BackgroundTransparency = 1,
		ClipsDescendants = false,
		Active = false,
	})

	local edgeMarker = Gui.frame(canvas, {
		Name = "OffscreenKey",
		Size = UDim2.fromOffset(10, 10),
		Rotation = 45,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Interactable = false,
		Visible = false,
		ZIndex = 10,
	})

	local edgeBadge = Gui.frame(canvas, {
		Name = "EdgeValueBadge",
		Size = UDim2.fromOffset(0, 14),
		AutomaticSize = Enum.AutomaticSize.X,
		Interactable = false,
		Visible = false,
		ZIndex = 11,
	})
	Gui.corner(edgeBadge, 7)
	Gui.stroke(edgeBadge, Styles.A.selected)

	local padding = Instance.new("UIPadding")
	padding.PaddingLeft, padding.PaddingRight = UDim.new(0, 5), UDim.new(0, 5)
	padding.Parent = edgeBadge

	local edgeLabel = Gui.label(edgeBadge, {
		Name = "Text",
		Size = UDim2.fromOffset(0, 14),
		AutomaticSize = Enum.AutomaticSize.X,
		TextSize = 10,
		Font = Enum.Font.Gotham,
		TextColor3 = Tokens.colors.badgeText,
		ZIndex = 12,
	})

	local box = Gui.frame(
		plot,
		{ BackgroundColor3 = Styles.A.selected, BackgroundTransparency = 0.8, ZIndex = 8, Visible = false }
	)
	Gui.stroke(box, Styles.A.selected)

	return {
		root = root,
		canvas = canvas,
		plot = plot,
		edgeMarker = edgeMarker,
		edgeBadge = edgeBadge,
		edgeLabel = edgeLabel,
		box = box,
	}
end

function Building.close(self: Contract.Graph)
	local root, scope = self.root, self.scope
	scope:addCleanup(function()
		self:cancelGeometry()
		self.renderer:close()

		if self.classicGrid then
			self.classicGrid.close()
			self.classicGrid = nil
		end
	end)

	scope:track(root.Destroying:Connect(function()
		self.renderer.feedback.stop()
		self.bump.stop()
	end))
end

-- Creates the labels, the grid lines and the handles once. Drawing only shows and moves them.
function Building.fill(self: Contract.Graph)
	local root, canvas, plot, scope = self.root, self.canvas, self.plot, self.scope
	for i = 1, 2 do
		table.insert(
			self.badges,
			Gui.label(plot, {
				Name = if i == 1 then "DragTime" else "DragValue",
				Text = "",
				Visible = false,
				Size = UDim2.fromOffset(58, 20),
				BackgroundTransparency = 0.1,
				Font = Enum.Font.RobotoMono,
				TextTruncate = Enum.TextTruncate.None,
				BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
				TextColor3 = if i == 1 then Gui.colors.blue else Gui.colors.curve,
				TextXAlignment = Enum.TextXAlignment.Center,
				ZIndex = 12,
			})
		)

		Gui.corner(self.badges[i], 2)
		Gui.stroke(self.badges[i], Gui.tint("border", Gui.colors.border))
	end

	for _ = 1, 24 do
		table.insert(self.xGrid, {
			line = Gui.frame(canvas, { ZIndex = 1 }),
			label = Gui.label(root, { TextSize = 10, Size = UDim2.fromOffset(62, 18) }),
		})

		table.insert(self.yGrid, {
			line = Gui.frame(canvas, { ZIndex = 1 }),
			label = Gui.label(
				root,
				{ TextSize = 10, TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.fromOffset(46, 18) }
			),
		})
	end

	for _ = 1, 192 do
		table.insert(self.minor, Gui.frame(canvas, { ZIndex = 1, Visible = false }))
	end

	for i = 1, 4 do
		table.insert(self.handleLines, Gui.frame(plot, { ZIndex = 5, Visible = false }))

		local handle = Gui.frame(plot, {
			Name = if i <= 2 then "EnvelopeHandle" else "TangentHandle",
			Size = UDim2.fromOffset(10, 10),
			AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = 6,
			Visible = false,
			Active = true,
			InputSink = Enum.InputSink.All,
			BackgroundTransparency = 1,
		})

		local visual = Gui.frame(handle, {
			Name = "Visual",
			Size = UDim2.fromScale(1, 1),
			Active = false,
			Interactable = false,
			InputSink = Enum.InputSink.None,
			ZIndex = 6,
		})
		Gui.corner(visual, if i <= 2 then 2 else 10)

		if i <= 2 then
			self.envelopeWhiskers[i] = EnvelopeWhisker.new(plot, self.handleLines[i], visual, canvas, scope)
		end

		table.insert(self.handleVisuals, visual)
		table.insert(self.handles, handle)

		scope:track(handle.InputBegan:Connect(function(event)
			self:press(event)
		end))
	end

	self.handleTips = HandleTips.new(self.handleVisuals, scope)
end

function Building.connect(self: Contract.Graph)
	local root, canvas, plot = self.root, self.canvas, self.plot
	local input, scope = self.input, self.scope

	-- One step of a window edge reports the size of both frames. Drawing for each report
	-- repeats the whole graph, and a hidden graph is drawn when its page opens.
	local function resized()
		if self.drawing or not self:shown() or not self:sizeChanged() then
			return
		end

		self:render()
	end

	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(resized))

	scope:track(plot:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if self.captureSize and self.captureSize ~= PanelScale.logicalSize(plot) then
			self.input:finish(true)
		end

		resized()
	end))

	scope:track(canvas.InputChanged:Connect(function(event)
		self:wheel(event)
	end))

	scope:track(canvas.InputBegan:Connect(function(event)
		self:press(event)
	end))

	scope:track(canvas.MouseMoved:Connect(function()
		self:hoverPoint(input:position(plot))
	end))

	scope:track(canvas.MouseLeave:Connect(function()
		self:setHovered(nil)
	end))
end

return Building
