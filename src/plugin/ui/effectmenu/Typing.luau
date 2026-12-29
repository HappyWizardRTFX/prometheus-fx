--!strict
-- The fields for the name and the search.

local Context = require(script.Parent.Context)

local Typing = {}

-- Connects the fields.
function Typing.create(menu: Context.Context)
	local scope = menu.scope
	local model = menu.model
	local search = menu.search
	local name = menu.name

	scope:track(name:GetPropertyChangedSignal("Text"):Connect(function()
		if not menu.suppressText and menu.opened then
			model:setName(name.Text)
			menu.refresh()
		end
	end))

	scope:track(name.FocusLost:Connect(function(enter)
		if menu.suppressBlur or menu.suspendBlur or not menu.opened or not model.draft then
			return
		end

		local ownEpoch, draft = menu.epoch, model.draft
		local intent = menu.capture("Commit")
		task.defer(function()
			if
				menu.opened
				and ownEpoch == menu.epoch
				and model.draft == draft
				and not menu.destroyed
				and not menu.busy
			then
				menu.submit(intent)
			end
		end)

		if enter then
			menu.input:hideHints()
		end
	end))

	scope:track(search:GetPropertyChangedSignal("Text"):Connect(function()
		if menu.suppressText or not menu.opened then
			return
		end

		menu.query, menu.subId, menu.subWire = search.Text, nil, nil
		menu.list.CanvasPosition = Vector2.zero
		menu.refresh()

		if menu.query == "" and model.view then
			menu.showId(model.view.current)
		end
	end))
end

return Typing
