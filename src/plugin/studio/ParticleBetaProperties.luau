--!strict
local Beta = {}

Beta.names = table.freeze({
	"AlphaErosion",
	"DetailEnabled",
	"DetailContent",
	"DetailSize",
	"DetailSquash",
	"DetailRotation",
	"DetailRotSpeed",
	"DetailScrollSpeedX",
	"DetailScrollSpeedY",
	"WarpEnabled",
	"WarpContent",
	"WarpSize",
	"WarpSquash",
	"WarpRotation",
	"WarpRotSpeed",
	"WarpScrollSpeedX",
	"WarpScrollSpeedY",
	"BaseWarpStrength",
	"DetailWarpStrength",
})

function Beta.isContent(name: string): boolean
	return name == "DetailContent" or name == "WarpContent"
end

return Beta
