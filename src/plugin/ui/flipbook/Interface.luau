--!strict
-- What View.new returns.
local Geometry = require(script.Parent.Parent.TextureGeometry)
local Properties = require(script.Parent.Parent.Parent.studio.FlipbookProperties)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(flip: Context.Context)
	local grid = flip.grid
	local window = flip.window
	local paint = flip.paint
	local stop = flip.stop
	local closeMenu = flip.closeMenu
	local canQuick = flip.canQuick

	return {
		window = window,
		menu = flip.menu,
		sheet = flip.sheet,
		layout = flip.layout,
		layoutIcon = flip.layoutIcon,
		play = flip.play,
		caption = flip.caption,
		toggle = flip.togglePlay,
		choose = flip.choose,
		resetSingle = flip.resetSingle,
		openMenu = flip.toggleMenu,
		closeMenu = closeMenu,

		key = function(name: string): boolean
			if not canQuick() or (name ~= "Escape" and name ~= "Return" and name ~= "KeypadEnter") then
				return false
			end

			closeMenu(name ~= "Escape")
			return true
		end,

		canQuick = canQuick,

		typing = function()
			return flip.speedBox:IsFocused()
				or flip.columnsBox:IsFocused()
				or flip.rowsBox:IsFocused()
				or flip.bothBox:IsFocused()
		end,

		setWidth = flip.setWidth,

		index = function()
			return flip.frame
		end,

		connections = function()
			return if flip.heartbeat then 1 else 0
		end,

		frameSize = function(size: Vector2?): Vector2?
			if not flip.heartbeat then
				return size
			end

			-- A loaded sheet can be sampled by UV cell even when Studio denies an
			-- EditableImage read. Use the same square fit as the unresolved atlas.
			local atlas = size or Vector2.one
			return Vector2.new(atlas.X / flip.columns, atlas.Y / flip.rows)
		end,

		project = function(projection: Geometry.Projection, viewport: Vector2)
			flip.resize()
			local size, offset = projection.rendered, projection.offset + projection.center
			local playing = flip.heartbeat ~= nil and projection.drawable
			window.Visible = playing

			if playing then
				window.Size = UDim2.fromOffset(size.X, size.Y)
				window.Position = UDim2.new(0.5, offset.X, 0.5, offset.Y)
			end

			if
				not playing
				and flip.showing
				and projection.drawable
				and projection.known
				and flip.state.FlipbookLayout ~= Helpers.layouts.None
			then
				grid.render((viewport - size) / 2 + offset, size, viewport, flip.columns, flip.rows)
			else
				grid.hide()
			end
		end,

		sync = function(
			visible: boolean,
			nextState: Properties.State,
			nextMode: Enum.ParticleFlipbookMode,
			reset: boolean
		): boolean
			local nextColumns, nextRows = Properties.grid(nextState)
			local nextSpeed = Properties.speed(nextState.FlipbookFramerate)

			local resized = flip.columns ~= nextColumns
				or flip.rows ~= nextRows
				or flip.state.FlipbookLayout ~= nextState.FlipbookLayout
			local rephase = resized or flip.speed ~= nextSpeed or flip.mode ~= nextMode
			local changed = rephase or flip.showing ~= visible or reset

			if
				rephase
				or reset
				or nextState.FlipbookFramerate ~= flip.state.FlipbookFramerate
				or nextState.FlipbookSizeX ~= flip.state.FlipbookSizeX
				or nextState.FlipbookSizeY ~= flip.state.FlipbookSizeY
			then
				flip.revision += 1
			end

			flip.showing, flip.state, flip.mode, flip.columns, flip.rows, flip.speed =
				visible, nextState, nextMode, nextColumns, nextRows, nextSpeed

			if reset or not visible then
				closeMenu()
			end

			if
				reset
				or not visible
				or flip.state.FlipbookLayout == Helpers.layouts.None
				or flip.columns * flip.rows <= 1
			then
				changed = stop() or changed
			elseif flip.heartbeat and rephase then
				flip.frame, flip.phase = 0, 0
				flip.positionFrame()
			end

			flip.paintSelection()

			for _, item in flip.fields do
				if not item.box:IsFocused() and not item.draft.editing() and not item.draft.retain() then
					item.box.Text = string.format("%.9g", item.read())
				end
			end

			paint()
			return changed
		end,

		deactivate = function()
			closeMenu()
			flip.showing = false
			stop()
			grid.hide()
			paint()
		end,
	}
end

return Interface
