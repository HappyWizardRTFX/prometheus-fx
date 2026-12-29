--!strict
local Graph = require(script.Parent.Parent.ui.GraphView)
local Preferences = require(script.Parent.Parent.editor.Preferences)

local Projection = {}

export type Fields = { [string]: boolean }

local graphFields = {
	"autoShrink",
	"edgeBehavior",
	"growSpeed",
	"crossing",
	"dragValues",
	"bumpAtLimits",
	"snap",
	"snapStep",
}

local liveFields = {
	"themeMode",
	"lightBrightness",
	"accent",
	"accentCustom",
	"themeTint",
	"style",
	"envelopeFill",
	"gridStyle",
	"panelScale",
	"popupScale",
	"showMutedInExplorer",
	"autoGameScript",
	"textureCopyLabel",
	"quickMenu",
	"keepInRange",
	"inspectorHeight",
	"railWidth",
	"keyShapeBar",
	"lifeStrip",
	"emptySelection",
	"otherSelection",
	"showTooltips",
	"newLeftMenu",
	"newRightMenu",
	"newEffectTexture",
	"mouse",
	"shortcuts",
}

function Projection.new(model: Preferences.Settings, graph: Graph.Graph, apply: (Fields) -> ())
	local values: any = model
	local projected: { [string]: any } = {}

	for _, fields in { graphFields, liveFields } do
		for _, field in fields do
			projected[field] = values[field]
		end
	end

	return function(fields: Fields?)
		local dirty = if fields then table.clone(fields) else {}

		for _, names in { graphFields, liveFields } do
			for _, field in names do
				local value = values[field]
				if projected[field] ~= value then
					projected[field] = value
					dirty[field] = true
				end
			end
		end

		for _, field in graphFields do
			if dirty[field] then
				(graph :: any)[field] = values[field]
			end
		end

		if dirty.bumpAtLimits and not graph.bumpAtLimits then
			graph.bump.stop()
		end

		if next(dirty) then
			apply(dirty)
		end
	end
end

return Projection
