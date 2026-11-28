--!strict
--[[
	PetService — tells every client which Starling follows each player: the one that earns the
	most (Economy.bestStarling), as Player attributes PetRarity (0 = none) and PetShiny. Clients
	build and animate the pets locally (PetController), so following costs no network traffic.
	Updated whenever the player's data changes (a hatch, a raid loss, a rebirth).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Economy = require(ReplicatedStorage.Shared.Game.Economy)
local PlayerDataSchema = require(ServerScriptService.Server.Systems.Persistence.PlayerDataSchema)
local PlayerDataService = require(ServerScriptService.Server.Services.PlayerDataService)

local PetService = {
	name = "PetService",
}

function PetService.sync(player: Player, data: PlayerDataSchema.PlayerData)
	local best = Economy.bestStarling(data.starlings)
	local rarity = if best then best.rarity else 0
	local shiny = if best then best.shiny else false
	-- SetAttribute replicates even when the value is unchanged: skip no-ops.
	if player:GetAttribute("PetRarity") ~= rarity then
		player:SetAttribute("PetRarity", rarity)
	end
	if player:GetAttribute("PetShiny") ~= shiny then
		player:SetAttribute("PetShiny", shiny)
	end
end

function PetService.init(_self: any)
	PlayerDataService.loaded:connect(PetService.sync)
	PlayerDataService.changed:connect(PetService.sync)
end

function PetService.start(_self: any)
	-- Event-driven: nothing to run.
end

return PetService
