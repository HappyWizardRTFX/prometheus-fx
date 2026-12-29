--!strict
local Raster = require(script.Parent.ExampleRaster)

local Grid = {}

type Controller = { line: (Frame, boolean, number?) -> (), close: () -> () }

function Grid.new(): Controller?
	local data = require(script.Parent.StudioGraphMasterData) :: any

	local opened, vertical = pcall(Raster.new, { data.vertical })
	if not opened then
		return nil
	end

	local ok, horizontal = pcall(Raster.new, { data.horizontal })
	if not ok then
		vertical.close()
		return nil
	end

	local labels: { [Frame]: ImageLabel? } = {}
	local function createLabel(frame: Frame): ImageLabel
		local label = Instance.new("ImageLabel")
		label.Name, label.BackgroundTransparency, label.Size, label.ZIndex =
			"ClassicDashes", 1, UDim2.fromScale(1, 1), frame.ZIndex
		label.Interactable, label.ScaleType, label.Parent = false, Enum.ScaleType.Tile, frame
		labels[frame] = label

		return label
	end

	local closed = false

	return {
		line = function(frame: Frame, isVertical: boolean, transparency: number?)
			if closed then
				return
			end

			frame.BackgroundTransparency = 1
			local label = labels[frame] or createLabel(frame)
			label.ImageTransparency = transparency or 0
			label.ImageContent = Content.fromObject(if isVertical then vertical.image else horizontal.image)
			label.TileSize = UDim2.fromOffset(if isVertical then 1 else 16, if isVertical then 16 else 1)
		end,

		close = function()
			if closed then
				return
			end

			closed = true

			for frame, label in labels do
				if label then
					label:Destroy()
				end

				if frame.Parent then
					frame.BackgroundTransparency = 0
				end
			end

			table.clear(labels)
			vertical.close()
			horizontal.close()
		end,
	}
end

return Grid
