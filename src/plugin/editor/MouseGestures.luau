--!strict
-- The mouse controls and what they do. Its parts are in the folder mousegestures.
local Contract = require(script.Parent.mousegestures.Contract)
local Catalogue = require(script.Parent.mousegestures.Catalogue)
local Reading = require(script.Parent.mousegestures.Reading)
local Matching = require(script.Parent.mousegestures.Matching)
local Conflicts = require(script.Parent.mousegestures.Conflicts)
local Loading = require(script.Parent.mousegestures.Loading)

local Gestures = { settingsVersion = 7 }

export type Spec = Contract.Spec

Gestures.groups = table.freeze({ "Panel", "Curves", "Color", "Emitter", "Texture", "Numbers", "New" })

export type Gesture = Contract.Gesture
export type Conflict = Contract.Conflict

-- All mouse controls.
Gestures.rows = Catalogue.rows
Gestures.defaults = Catalogue.defaults
Gestures.byId = Catalogue.byId

-- Reads a mouse control.
Gestures.label = Reading.label
Gestures.format = Reading.format
Gestures.parse = Reading.parse
Gestures.options = Reading.options
Gestures.value = Reading.value

-- Compares a press with the chosen controls.
Gestures.lineClick = Matching.lineClick
Gestures.held = Matching.held
Gestures.matches = Matching.matches
Gestures.changed = Matching.changed

-- Finds two controls that use the same gesture.
Gestures.conflict = Conflicts.conflict
Gestures.change = Conflicts.change
Gestures.swap = Conflicts.swap
Gestures.turnOtherOff = Conflicts.turnOtherOff
Gestures.validate = Conflicts.validate
Gestures.conflictCount = Conflicts.conflictCount

-- Reads saved mouse controls.
Gestures.load = Loading.load
Gestures.legacy = Loading.legacy

return Gestures
