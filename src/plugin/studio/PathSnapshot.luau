--!strict
local Model = require(script.Parent.Parent.editor.PathModel)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Temporary = require(script.Parent.TemporaryPreview)
local Timing = require(script.Parent.SpawnTiming)
local Scope = require(script.Parent.Parent.ui.Scope)

local Snapshot = {}

type ReadAuthored = (ParticleEmitter, string) -> (any, string?)

local properties = table.freeze({
	"EmissionDirection",
	"Shape",
	"ShapeStyle",
	"ShapePartial",
	"TimeScale",
	"LockedToPart",
	"ShapeInOut",
	"Speed",
	"SpreadAngle",
	"Lifetime",
	"Rate",
	"Color",
	"Acceleration",
	"Drag",
	"VelocityInheritance",
	"WindAffectsDrag",
})

function Snapshot.carrier(emitter: ParticleEmitter): (Attachment | BasePart)?
	local parent = emitter.Parent
	if not parent or not emitter:IsDescendantOf(workspace) or Temporary.is(emitter) then
		return nil
	end

	if parent:IsA("Attachment") then
		return parent
	end

	return if Schema.isPartContainer(parent) then parent :: BasePart else nil
end

local function partOf(carrier: Attachment | BasePart): BasePart?
	local base = if Schema.isPartContainer(carrier)
		then carrier
		else carrier:FindFirstAncestorWhichIsA("BasePart")

	return if base and Schema.isPartContainer(base) then base :: BasePart else nil
end

function Snapshot.bone(carrier: Attachment | BasePart): Bone?
	return if carrier:IsA("Bone")
		then carrier
		elseif carrier:IsA("Attachment") then carrier:FindFirstAncestorWhichIsA("Bone")
		else nil
end

function Snapshot.pose(carrier: Attachment | BasePart, bone: Bone?): CFrame
	local pose = if carrier:IsA("Attachment") then carrier.WorldCFrame else carrier.CFrame
	return if bone then bone.TransformedWorldCFrame * bone.WorldCFrame:ToObjectSpace(pose) else pose
end

function Snapshot.watch(
	emitter: ParticleEmitter,
	carrier: Attachment | BasePart,
	scope: Scope.Scope,
	dirty: () -> (),
	rebind: () -> ()
)
	for _, property in properties do
		scope:track(emitter:GetPropertyChangedSignal(property):Connect(dirty))
	end

	scope:track(emitter.AttributeChanged:Connect(function(name)
		if Schema.isScheduleAttribute(name) or name == "PFXSpawnVersion" then
			dirty()
		end
	end))

	scope:track(emitter.AncestryChanged:Connect(rebind))
	scope:track(workspace:GetPropertyChangedSignal("GlobalWind"):Connect(dirty))
	local base = partOf(carrier)
	if base then
		for _, property in { "AssemblyLinearVelocity", "AssemblyAngularVelocity", "AssemblyCenterOfMass" } do
			scope:track(base:GetPropertyChangedSignal(property):Connect(dirty))
		end
	end

	if carrier:IsA("Bone") then
		scope:track(carrier:GetPropertyChangedSignal("Transform"):Connect(dirty))
	end

	scope:track(carrier:GetPropertyChangedSignal("CFrame"):Connect(dirty))

	if Schema.isPartContainer(carrier) then
		scope:track((carrier :: BasePart):GetPropertyChangedSignal("Size"):Connect(dirty))
	else
		scope:track(carrier.AncestryChanged:Connect(rebind))
		local ancestor = carrier.Parent
		while ancestor do
			if ancestor:IsA("Attachment") then
				scope:track(ancestor:GetPropertyChangedSignal("CFrame"):Connect(dirty))
			elseif Schema.isPartContainer(ancestor) then
				scope:track((ancestor :: BasePart):GetPropertyChangedSignal("CFrame"):Connect(dirty))
			end

			if ancestor:IsA("Bone") then
				scope:track(ancestor:GetPropertyChangedSignal("Transform"):Connect(dirty))
			elseif Schema.isPartContainer(ancestor) or ancestor:IsA("Terrain") then
				break
			end

			ancestor = ancestor.Parent
		end
	end
end

function Snapshot.read(
	emitter: ParticleEmitter,
	carrier: Attachment | BasePart,
	authored: ReadAuthored
): Model.Snapshot?
	local life = authored(emitter, "Lifetime")
	if typeof(life) ~= "NumberRange" then
		return nil
	end

	local color = authored(emitter, "Color")
	local authoredRate = authored(emitter, "Rate")
	local rate = if type(authoredRate) == "number" then authoredRate else emitter.Rate
	local config = if Schema.hasV2(emitter) then Schema.readV2(emitter, rate) else nil
	local either = if config then config.lifeEither else nil
	if either then
		local low, high = Timing.eitherBounds(either)
		life = NumberRange.new(low, high)
	end

	local base = partOf(carrier)
	local pose = Snapshot.pose(carrier, Snapshot.bone(carrier))
	local motion = base and (emitter.VelocityInheritance ~= 0 or emitter.LockedToPart)

	return {
		pose = pose,
		partial = emitter.ShapePartial,
		locked = emitter.LockedToPart,
		timeScale = emitter.TimeScale,
		linear = if motion and base then base.AssemblyLinearVelocity else Vector3.zero,
		angular = if motion and base then base.AssemblyAngularVelocity else Vector3.zero,
		pivot = if motion and base then base.AssemblyCenterOfMass else pose.Position,
		globalWind = if emitter.WindAffectsDrag then workspace.GlobalWind else Vector3.zero,
		size = if Schema.isPartContainer(carrier) then (carrier :: BasePart).Size else nil,
		direction = emitter.EmissionDirection,
		shape = emitter.Shape.Name,
		style = emitter.ShapeStyle.Name,
		inOut = emitter.ShapeInOut.Name,
		speed = emitter.Speed,
		life = life,
		color = if typeof(color) == "ColorSequence" then color else emitter.Color,
		acceleration = emitter.Acceleration,
		spread = emitter.SpreadAngle,
		drag = emitter.Drag,
		inheritance = emitter.VelocityInheritance,
		wind = emitter.WindAffectsDrag,
	}
end

return Snapshot
