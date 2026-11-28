--!strict
--[[
	SettingsService — saves the ⚙️ preferences (sounds, effects, guide beam) with the player's data,
	so they survive a rejoin. The client applies the saved values from its first PlayerState.

	SetSetting(key, value): validated (known key, boolean, exact arity) and rate-limited. A setting
	only changes what the sender's own client shows and plays, so nothing else is checked.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local PlayerSettings = require(ReplicatedStorage.Shared.Config.PlayerSettings)
local Server = ServerScriptService.Server
local PlayerDataService = require(Server.Services.PlayerDataService)
local ServerConfig = require(Server.ServerConfig)
local ServerNet = require(Server.Systems.ServerNet)

local SettingsService = {
	name = "SettingsService",
}

-- Returns true when the stored value changed (false: not loaded yet, unchanged or invalid).
function SettingsService.set(player: Player, key: PlayerSettings.Key, value: boolean): boolean
	local data = PlayerDataService.peek(player)
	if data == nil or (data.settings :: any)[key] == value then
		return false
	end
	local changed = false
	local applied = PlayerDataService.update(player, function(draft)
		changed = PlayerSettings.apply(draft.settings, key, value)
	end)
	return applied and changed
end

function SettingsService.init(_self: any)
	ServerNet.onEvent("SetSetting", {
		validate = PlayerSettings.validateSet,
		rateLimit = ServerConfig.Network.SetSettingRateLimit,
	}, function(player: Player, key: PlayerSettings.Key, value: boolean)
		SettingsService.set(player, key, value)
	end)
end

function SettingsService.start(_self: any)
	-- Request-driven: nothing to run.
end

return SettingsService
