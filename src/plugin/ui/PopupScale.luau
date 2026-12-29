--!strict
local Sizes = require(script.Parent.Parent.editor.PopupSizes)
local Scope = require(script.Parent.Scope)
local PanelScale = require(script.Parent.PanelScale)
local Icons = require(script.Parent.Icons)

local Scale = {}
Scale.attribute = "PFXPopupScalePercent"

function Scale.factor(owner: Instance, independentPanel: boolean?): number
	if independentPanel then
		return Sizes.normalize(owner:GetAttribute(Scale.attribute)) / 100 / PanelScale.factor(owner)
	end

	return math.min(
		Sizes.normalize(owner:GetAttribute(Scale.attribute)) / 100,
		2.5 / PanelScale.factor(owner)
	)
end

function Scale.attach(
	frame: GuiObject,
	owner: Instance,
	scope: Scope.Scope,
	changed: (() -> ())?,
	minimum: Vector2?,
	independentPanel: boolean?
): UIScale
	local transform = Instance.new("UIScale")
	transform.Name, transform.Parent = "PopupScale", frame

	local function effective(): number
		local factor = Scale.factor(owner, independentPanel)
		local parent = frame.Parent
		if minimum and parent and parent:IsA("GuiBase2d") then
			local available = PanelScale.logicalSize(parent)
			if available.X > 16 and available.Y > 16 then
				local fit = math.min((available.X - 16) / minimum.X, (available.Y - 16) / minimum.Y)

				-- UIScale stores float32. Leave one rounding unit so the
				-- fitted minimum stays inside the available bounds.
				factor = math.min(factor, fit * (1 - 2 ^ -23))
			end
		end

		return math.max(0.01, factor)
	end

	transform.Scale = effective()
	local panel: GuiObject? = nil
	local panelConnection: RBXScriptConnection? = nil
	local parent: Instance? = nil
	local parentConnection: RBXScriptConnection? = nil

	local function sync()
		if scope.destroyed or not frame.Parent then
			return
		end

		local factor = effective()
		if math.abs(transform.Scale - factor) < 1e-6 then
			return
		end

		PanelScale.invalidate()
		transform.Scale = factor
		Icons.refresh(frame)

		if changed then
			changed()
		end
	end

	local function watch()
		local nextPanel = PanelScale.panelRoot(owner)
		if nextPanel ~= panel then
			if panelConnection then
				panelConnection:Disconnect()
				panelConnection = nil
			end

			panel = nextPanel

			if nextPanel then
				panelConnection = nextPanel:GetAttributeChangedSignal(PanelScale.attribute):Connect(sync)
			end
		end

		local nextParent = frame.Parent
		if nextParent ~= parent then
			if parentConnection then
				parentConnection:Disconnect()
				parentConnection = nil
			end

			parent = nextParent

			if minimum and nextParent and nextParent:IsA("GuiBase2d") then
				parentConnection = nextParent:GetPropertyChangedSignal("AbsoluteSize"):Connect(sync)
			end
		end

		sync()
	end

	scope:track(owner:GetAttributeChangedSignal(Scale.attribute):Connect(sync))
	scope:track(owner.AncestryChanged:Connect(watch))
	scope:track(frame.AncestryChanged:Connect(watch))

	scope:addCleanup(function()
		if panelConnection then
			panelConnection:Disconnect()
			panelConnection = nil
		end

		if parentConnection then
			parentConnection:Disconnect()
			parentConnection = nil
		end
	end)

	watch()
	return transform
end

return Scale
