--!strict
-- Editing one property of several emitters. Its parts are in the folder groupauthoring.
local Contract = require(script.Parent.groupauthoring.Contract)
local Helpers = require(script.Parent.groupauthoring.Helpers)
local Members = require(script.Parent.groupauthoring.Members)
local Watching = require(script.Parent.groupauthoring.Watching)
local Staging = require(script.Parent.groupauthoring.Staging)
local Curves = require(script.Parent.groupauthoring.Curves)
local Lighting = require(script.Parent.groupauthoring.Lighting)

local Group = {}

export type Member = Contract.Member
export type Roster = Contract.Roster
export type Watcher = Contract.Watcher
export type CurvePorts = Contract.CurvePorts

Group.lightingKey = Helpers.lightingKey
Group.previewLimit = Helpers.previewLimit

-- Describes what the emitters have in common.
Group.order = Members.order
Group.blocked = Members.blocked
Group.numeric = Members.numeric
Group.describe = Members.describe
Group.inspectTexture = Members.inspectTexture
Group.gradientSummary = Members.gradientSummary

-- Follows changes of the emitters.
Group.watcher = Watching.watcher
Group.watch = Watching.watch

-- Shows a change before it is saved.
Group.previewStage = Staging.previewStage

-- Edits one curve for all emitters.
Group.curveBinding = Curves.curveBinding

-- Changes the light values of all emitters.
Group.lightingRoster = Lighting.lightingRoster
Group.applyLighting = Lighting.applyLighting
Group.beginEmission = Lighting.beginEmission

return Group
