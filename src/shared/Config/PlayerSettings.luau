--!strict
--[[
	PlayerSettings — the player preferences saved with their data (⚙️ panel): one list of keys for
	the client's Settings module, the persisted schema and the SetSetting remote.

	Adding a key changes the persisted shape: bump PlayerDataSchema.VERSION with a migration that
	adds it (isSettings accepts exactly these keys).

	API:
	  PlayerSettings.KEYS
	  PlayerSettings.defaults() -> Settings              (fresh table, everything on)
	  PlayerSettings.isSettings(value) -> boolean        (exactly KEYS, boolean values)
	  PlayerSettings.validateSet(args, count)            (Guard tuple for SetSetting(key, value))
	  PlayerSettings.apply(settings, key, value) -> boolean   (true when something changed)
]]

local Guard = require(script.Parent.Parent.Utils.Guard)

export type Key = "sounds" | "effects" | "guide"
export type Settings = {
	sounds: boolean,
	effects: boolean,
	guide: boolean,
}

local KEYS: { Key } = { "sounds", "effects", "guide" }
table.freeze(KEYS)

local known: { [string]: boolean } = {}
for _, key in KEYS do
	known[key] = true
end

local PlayerSettings = {
	KEYS = KEYS,
	validateSet = Guard.tuple(Guard.oneOf(KEYS :: { any }), Guard.boolean()),
}

function PlayerSettings.defaults(): Settings
	return { sounds = true, effects = true, guide = true }
end

function PlayerSettings.isSettings(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	local count = 0
	for key, flag in value :: { [any]: any } do
		if type(key) ~= "string" or not known[key] or type(flag) ~= "boolean" then
			return false
		end
		count += 1
	end
	return count == #KEYS
end

function PlayerSettings.apply(settings: Settings, key: Key, value: boolean): boolean
	if not known[key :: any] or type(value) ~= "boolean" then
		return false
	end
	local record = settings :: any
	if record[key] == value then
		return false
	end
	record[key] = value
	return true
end

return table.freeze(PlayerSettings)
