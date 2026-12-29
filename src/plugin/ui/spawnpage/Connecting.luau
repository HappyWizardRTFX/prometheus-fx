--!strict
-- Reacts to resizing, showing and closing.
local PanelScale = require(script.Parent.Parent.PanelScale)
local PageContext = require(script.Parent.PageContext)

local Connecting = {}

-- Connects the events.
function Connecting.create(page: PageContext.Context)
	local scope = page.scope
	local root = page.root
	local body = page.body
	local layouts = page.layouts

	local pendingLayout: thread? = nil
	local function requestLayout()
		if pendingLayout or scope.destroyed or not root.Visible then
			return
		end

		pendingLayout = task.defer(function()
			pendingLayout = nil

			if not scope.destroyed and root.Parent and root.Visible then
				page.render()
			end
		end)
	end

	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		-- Recovery must not wait an extra deferred frame with a valid root and
		-- suspended controls. The ordinary resize path still coalesces work.
		if
			root.Visible
			and not page.header.root.Visible
			and PanelScale.logicalSize(root).X >= 88
			and PanelScale.logicalSize(root).Y >= page.header.root.Size.Y.Offset + 36
		then
			page.render()
		end

		requestLayout()
	end))

	local lastBodyWidth = PanelScale.logicalSize(body).X
	scope:track(body:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if PanelScale.logicalSize(body).X ~= lastBodyWidth then
			lastBodyWidth = PanelScale.logicalSize(body).X
			requestLayout()
		end
	end))

	scope:track(root:GetPropertyChangedSignal("Visible"):Connect(function()
		if root.Visible then
			-- A width cached while hidden (narrow panel, other tab) is stale now.
			lastBodyWidth = PanelScale.logicalSize(body).X
			requestLayout()
		end

		if not root.Visible then
			page.closePopovers()

			if page.layout then
				page.layout.cancel()
			end

			page.footer.cancel()
		end
	end))

	scope:addCleanup(function()
		if pendingLayout then
			task.cancel(pendingLayout)
			pendingLayout = nil
		end

		for _, cached in layouts do
			cached.scope:destroy()
		end

		table.clear(layouts)
	end)
end

return Connecting
