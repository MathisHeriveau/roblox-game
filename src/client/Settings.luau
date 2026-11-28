--!strict
--[[
	Settings — the player's ⚙️ preferences on this client. Effects and sounds read these flags;
	`changed` fires with the key that changed.

	Saved with the player's data (PlayerSettings, SettingsService): StateController loads the saved
	values from the first PlayerState, and the ⚙️ panel sends every toggle with SetSetting.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerSettings = require(ReplicatedStorage.Shared.Config.PlayerSettings)
local Signal = require(ReplicatedStorage.Shared.Utils.Signal)

export type Key = PlayerSettings.Key

local Settings = {
	changed = Signal.new() :: Signal.Signal<Key>,
	LABELS = table.freeze({
		{ key = "sounds" :: Key, label = "Sound effects" },
		{ key = "effects" :: Key, label = "Flashes, shockwaves & camera shake" },
		{ key = "guide" :: Key, label = "Golden guide beam to your base" },
	}),
}

local values: PlayerSettings.Settings = PlayerSettings.defaults()

function Settings.get(key: Key): boolean
	return (values :: any)[key]
end

function Settings.set(key: Key, value: boolean)
	if PlayerSettings.apply(values, key, value) then
		Settings.changed:fire(key)
	end
end

function Settings.toggle(key: Key)
	Settings.set(key, not Settings.get(key))
end

-- Applies saved values (from the server: still untrusted). Malformed input changes nothing.
function Settings.load(saved: unknown)
	if not PlayerSettings.isSettings(saved) then
		return
	end
	for _, key in PlayerSettings.KEYS do
		Settings.set(key :: Key, (saved :: any)[key])
	end
end

return Settings
