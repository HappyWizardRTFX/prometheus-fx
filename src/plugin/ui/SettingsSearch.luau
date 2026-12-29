--!strict
local Context = require(script.Parent.settingssearch.Context)
local State = require(script.Parent.settingssearch.State)
local Header = require(script.Parent.settingssearch.Header)
local Results = require(script.Parent.settingssearch.Results)
local Sections = require(script.Parent.settingssearch.Sections)
local Rows = require(script.Parent.settingssearch.Rows)
local Painting = require(script.Parent.settingssearch.Painting)
local Refreshing = require(script.Parent.settingssearch.Refreshing)
local Opening = require(script.Parent.settingssearch.Opening)
local Connecting = require(script.Parent.settingssearch.Connecting)
local Interface = require(script.Parent.settingssearch.Interface)
-- Settings search (Concept 1: header loupe). Result rows call the same
-- Settings handlers as the cards in each tab, so every change keeps the
-- canonical validation, confirmation dialogs and Undo history.

local Search = {}

export type SettingInfo = Context.SettingInfo

export type Port = Context.Port

type Option = Context.Option

type Entry = Context.Entry

type MarkPool = Context.MarkPool

function Search.new(port: Port)
	local search = Context.new({
		port = port,
	})

	-- The search field and the results
	State.create(search)
	Header.create(search)
	Results.create(search)
	Sections.create(search)
	Rows.create(search)
	Painting.create(search)

	-- Searching
	Refreshing.create(search)
	Opening.create(search)
	Connecting.create(search)
	return Interface.create(search)
end

return Search
