--!strict
-- Draws the Curves page.
local PanelScale = require(script.Parent.Parent.ui.PanelScale)
local Icons = require(script.Parent.Parent.ui.Icons)
local Gui = require(script.Parent.Parent.ui.Gui)
local Help = require(script.Parent.Parent.ui.HelpContent)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Tokens = require(script.Parent.Parent.ui.DesignTokens)
local Context = require(script.Parent.Context)

local CurveRendering = {}

-- Defines the functions that draw the Curves page.
function CurveRendering.create(app: Context.Context)
	local preferences = app.preferences
	local view = app.view
	local colorContext = app.colorContext
	local graph = app.graph
	local lifeStrip = app.lifeStrip
	local controller = app.controller
	local menu = app.menu

	local function describeTools()
		for i, name in { "FitAll", "FitSelection" } do
			local model = Help.card("Keys", name, preferences.mouse, preferences.shortcuts)
			if model then
				Help.apply(view.tools[i], model)
			end
		end

		Help.apply(view.tools[3], {
			title = "Snap",
			width = 260,
			paragraphs = {
				{ text = if preferences.snap then "Snap is on." else "Snap is off.", literal = true },
			},
			rows = {
				{
					combo = "Click",
					result = if preferences.snap then "Turn Snap off" else "Turn Snap on",
				},
				{ combo = Help.combo("snap", preferences.mouse), result = "Open snap options" },
				{
					combo = "Hold " .. Help.combo("temporarySnap", preferences.mouse),
					result = "Flip Snap for this drag only",
				},
			},
		})
	end

	local function renderLifeStrip(s: Session.Session?)
		local showLife = view.root.Visible and view.lifeStrip.Visible and app.widget.Enabled
		lifeStrip.setActive(showLife)
		lifeStrip.setTexture(preferences.lifeStripTexture)

		if showLife then
			lifeStrip.render(
				s,
				graph.style,
				controller.target,
				if app.definition.valueEditor == "ColorGradient"
					then nil
					else { plot = graph.plot, bounds = graph.bounds },
				if colorContext.view and app.definition.id == Definitions.Brightness.id
					then colorContext.view.samples()
					else nil
			)
		end
	end

	local function renderSnapButton()
		local snapLit = if preferences.snapHeldGlow
				and graph.keyDrag
				and app.input.active
			then graph:snapping()
			else preferences.snap

		Icons.color(
			view.tools[3]:FindFirstChild("SnapIcon") :: Frame,
			if snapLit then app.theme.accentColor() else Gui.colors.muted
		)

		Gui.paint(
			view.tools[3],
			"BackgroundColor3",
			if snapLit
				then Gui.tint("selection", Tokens.colors.selFill)
				else Gui.tint("buttonFill", Gui.colors.button)
		)
	end

	local function statusMessage(s: Session.Session?, soloActive: boolean): string
		local message = if s then s.message else app.actionMessage

		if s and s.deleted then
			message = "Target removed."
		elseif s and s.readonly then
			message = "Read-only: "
				.. (if message ~= "" then message else "Unsupported curve data; original preserved.")
		elseif
			message == "Saved authoring uses an accepted native approximation"
			or string.find(message, "Native value loaded as a draft.", 1, true) == 1
			or (
				(app.definition.id == Definitions.Brightness.id or app.definition.id == Definitions.Color.id)
				and message == "Brightness exceeds the native Color key budget at the current tolerance."
			)
		then
			message = ""
		end

		if message == "" and not soloActive then
			message = app.isolation.feedback()
		end

		return message
	end

	local function renderCurves(soloActive: boolean, railWidth: number)
		local s = controller.session
		app.renderRangeNotice()
		view.root:SetAttribute("ShapeBar", preferences.keyShapeBar)
		view.root:SetAttribute("LifeStrip", preferences.lifeStrip)
		view.resize()

		if app.curveRow then
			app.curveRow.render()
		end

		graph.bumpAtLimits = preferences.bumpAtLimits
		if not graph.bumpAtLimits then
			graph.bump.stop()
		end

		if not preferences.modeFeedback then
			graph.pendingPulse = nil
			graph.renderer.feedback.stop()
		end

		describeTools()

		if view.shapeBar.Visible then
			app.shapeBar.render(s, PanelScale.logicalSize(view.root).X + railWidth, preferences.shortcuts)
		end

		app.inspector.render()
		view.empty.Visible = s == nil or s.deleted
		graph.root.Visible = not view.empty.Visible and app.definition.valueEditor ~= "ColorGradient"
		view.emptyLabel.Text = if s and s.deleted then "Target removed" else "Select an emitter"
		if colorContext.view then
			local brightness = app.definition.id == Definitions.Brightness.id
			local target = controller.target
			colorContext.view.render(
				brightness or app.definition.id == Definitions.Color.id,
				brightness,
				if target and target:IsA("ParticleEmitter") then target else nil,
				s,
				controller.colorLighting
			)
		end

		renderLifeStrip(s)

		if menu.frame.Visible then
			menu.update(s)
		end

		renderSnapButton()
		view.setStatus(statusMessage(s, soloActive), s)
	end
	app.renderCurves = renderCurves
end

return CurveRendering
