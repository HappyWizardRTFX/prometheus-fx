--!strict
local Catalog = {}
Catalog.curve = {
	"CurveBehavior",
	"EdgeBehavior",
	"RefitOnRelease",
	"GrowSpeed",
	"CurveLook",
	"ShapeBar",
	"LifeStrip",
	"LifeStripTexture",
	"DragValues",
	"SnapGlow",
	"Bump",
	"ModeFeedback",
	"NewKeyShape",
	"BottomNumbers",
	"CurveGame",
	"FitAccuracy",
	"CurveRecommended",
	"CurveRules",
}

Catalog.panel = {
	"PanelHeading",
	"PanelSize",
	"ShowTooltips",
	"MutedInExplorer",
	"NewButton",
	"RailColumn",
	"SelectionPolicy",
	"NewEffects",
	"ResetAllSettings",
	"PanelGame",
	"GameScript",
	"GameCopy",
}

function Catalog.context(
	module: string,
	editor: string
): { label: string?, page: string, icon: string?, fitAccuracy: boolean? }
	if module == "Curves" then
		return { label = "Curve", page = "Editor", icon = "CurveTab", fitAccuracy = editor ~= "ColorGradient" }
	elseif module == "Texture" then
		return { label = "Texture", page = "Texture", icon = "Texture" }
	elseif module == "Emitter" then
		return { label = "Emitter", page = "Emitter", icon = "EmitterTab" }
	end

	return { page = "Theme" }
end

return Catalog
