--!strict
-- Writes the entries of the settings list. The three usual kinds have their own function.
local Fold = require(script.Parent.Parent.Parent.editor.PresetNames)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local CatalogWriter = {}

-- Writes entries of the usual kinds into the list.
export type Writer = {
	port: Context.Port,
	prefs: any,
	invoke: (string, any?) -> any,
	list: { Context.Entry },
	add: (entry: any) -> (),
	toggle: (page: string, id: string, title: string, hint: string, icon: string?, words: string?) -> (),
	choice: (
		page: string,
		id: string,
		title: string,
		hint: string,
		options: { Context.Option },
		get: () -> string,
		set: (string) -> any,
		words: string?
	) -> (),
	open: (page: string, id: string, title: string, hint: string, words: string?, blocked: any?) -> (),
}

function CatalogWriter.new(port: Context.Port): Writer
	local invoke = port.invoke
	local list: { Context.Entry } = {}
	local function add(entry: any)
		entry.order = #list + 1
		entry.folded = Fold.key(
			(Helpers.sectionLabel[entry.page] or entry.page)
				.. " "
				.. entry.title
				.. " "
				.. entry.hint
				.. " "
				.. (entry.words or "")
		)
		table.insert(list, entry :: Context.Entry)
	end

	local function toggle(
		page: string,
		id: string,
		title: string,
		hint: string,
		icon: string?,
		words: string?
	)
		add({
			id = id,
			page = page,
			kind = "toggle",
			title = title,
			hint = hint,
			icon = icon,
			words = words,
			example = id,

			get = function()
				return port.toggleValue(id)
			end,

			set = function()
				return invoke(id)
			end,
		})
	end

	local function choice(
		page: string,
		id: string,
		title: string,
		hint: string,
		options: { Context.Option },
		get: () -> string,
		set: (string) -> any,
		words: string?
	)
		add({
			id = id,
			page = page,
			kind = "choice",
			title = title,
			hint = hint,
			options = options,
			words = words,
			example = id,
			get = get,
			set = set,
		})
	end

	local function open(page: string, id: string, title: string, hint: string, words: string?, blocked: any?)
		add({
			id = id,
			page = page,
			kind = "open",
			title = title,
			hint = hint,
			words = words,
			button = "Open",
			blocked = blocked,

			set = function()
				return port.reveal(page, id)
			end,
		})
	end

	return {
		port = port,
		prefs = port.prefs,
		invoke = port.invoke,
		list = list,
		add = add,
		toggle = toggle,
		choice = choice,
		open = open,
	}
end

return CatalogWriter
