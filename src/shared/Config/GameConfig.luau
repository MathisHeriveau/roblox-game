--!strict
--[[
	GameConfig — Comet Raiders tuning shared by server and client.

	Everything under src/shared replicates to every client, so this file is PUBLIC: never put
	secrets or server-only policy here (use src/server/ServerConfig.luau instead).
	Rarities, zones and upgrades live in their own Config modules.
]]

local GameConfig = {
	Map = table.freeze({
		-- Same seed => identical island on every server (deterministic generation).
		Seed = 20261112,
		-- Never let neighbouring walkable tiles differ by more than this (studs): keeps every
		-- zone reachable on foot from the hub.
		MaxStep = 6,
		-- Rock underside of the floating island: bottom = -(UndersideBase + (radius - d) * UndersideSlope).
		UndersideBase = 10,
		UndersideSlope = 2.4,
		-- Decoration densities (fraction of eligible tiles).
		TreeChance = 0.1,
		CrystalChance = 0.14,
		RockChance = 0.1,
		PillarChance = 0.12,
		-- Landmarks.
		Arches = 4,
		Volcanoes = 2,
		-- Separate floating islands of the outer zone, each served by a jump pad and a return pad.
		SkyIslands = 7,
		-- Studs/s² — must match Workspace.Gravity for jump pads to land where planned.
		Gravity = 196.2,
		-- Decorative islands floating beyond the playable world.
		FloatingIslands = 12,
	}),

	Base = table.freeze({
		PlotCount = 8,
		-- Distance from the island centre to each plot centre (studs).
		PlotRingRadius = 52,
		-- Square plot side (studs).
		PlotSize = 28,
		-- Pedestals laid out in a grid at the back of each plot (12 = max slots).
		PedestalColumns = 4,
		PedestalRows = 3,
		CollectPadRadius = 4.5,
		IncomeTickSeconds = 1,
	}),

	Economy = table.freeze({
		BaseWalkSpeed = 18,
		SpeedPerLevel = 2,
		BaseCapacity = 1,
		BaseMagnetRadius = 6,
		MagnetPerLevel = 2.5,
		BaseSlots = 4,
		-- Each carried shard slows you down by this fraction, never below MinCarrySpeedFactor.
		CarryPenaltyPerShard = 0.06,
		MinCarrySpeedFactor = 0.7,
		-- A Starling that does not fit is sold for this many seconds of its income.
		SellSeconds = 30,
		RebirthBaseCost = 1000000,
		-- Each rebirth adds this to the permanent income multiplier.
		RebirthBonus = 0.5,
		-- Starlings keep working while you are away, at a reduced rate and for a limited time.
		OfflineRate = 0.25,
		OfflineCapSeconds = 2 * 60 * 60,
		-- XP needed to go from level n to n + 1 = floor(XpBase * n ^ XpExponent).
		XpBase = 40,
		XpExponent = 1.5,
		-- Starling Index: each discovered entry (rarity x shiny) adds this to the income multiplier.
		IndexBonusPerEntry = 0.02,
		-- Discovery reward = this many seconds of that Starling's income (at least MinDiscoveryReward).
		DiscoveryRewardSeconds = 120,
		MinDiscoveryReward = 50,
		-- Daily reward: claimable every DailyCooldownSeconds; missing DailyResetSeconds resets the streak.
		DailyCooldownSeconds = 20 * 60 * 60,
		DailyResetSeconds = 48 * 60 * 60,
		DailyStreakLength = 7,
		DailyBaseReward = 150,
		-- Each streak day also pays this many seconds of current income.
		DailyIncomeSeconds = 45,
	}),

	Events = table.freeze({
		-- Shards scattered when the server starts so the island is never empty.
		InitialShards = 12,
		MeteorIntervalSeconds = 40,
		MeteorBase = 6,
		MeteorPerPlayer = 2,
		MeteorMax = 18,
		-- Seconds between the meteor launch (VFX) and the shard becoming collectable.
		ImpactDelaySeconds = 1.4,
		ShardLifetimeSeconds = 90,
		MaxActiveShards = 70,
		CometIntervalSeconds = 210,
		CometWarningSeconds = 25,
		CometImpactDelaySeconds = 2.6,
		-- Extra regular shards blasted around a comet crater.
		CometScatter = 6,
		-- Welcome drop for a player who never delivered a shard: common shards in the meadow just
		-- outside their base, a few seconds after joining (they fall as meteors).
		StarterShards = 3,
		StarterDelaySeconds = 6,
		StarterMinDistance = 24,
		StarterSpacing = 12,
		-- ⚡ LUCKY STORM (Game/Luck): every LuckIntervalSeconds, LuckDurationSeconds of x
		-- LuckMultiplier odds (rarer shards, shinies) and showers LuckShowerSpeedup times as often,
		-- announced LuckWarnSeconds ahead. The first one comes soon after a server starts.
		LuckFirstSeconds = 150,
		LuckIntervalSeconds = 540,
		LuckDurationSeconds = 150,
		LuckWarnSeconds = 60,
		LuckMultiplier = 2,
		LuckShowerSpeedup = 2,
	}),

	Carry = table.freeze({
		-- Vertical spacing between stacked shards above the head (studs).
		StackSpacing = 1.9,
		StackOffset = 2.6,
		-- A dropped shard cannot be re-grabbed by its previous carrier for this long.
		DropBlockSeconds = 1.5,
		DroppedLifetimeSeconds = 45,
	}),

	Bump = table.freeze({
		Range = 9,
		CooldownSeconds = 2.5,
		-- A bumped player cannot be bumped again for this long.
		ImmunitySeconds = 3,
		KnockbackForce = 70,
		-- Escape boost: a bumped player gets a short speed burst to get away (owner's idea).
		EscapeBoostFactor = 1.35,
		EscapeBoostSeconds = 3,
	}),

	Raid = table.freeze({
		-- A base lock (shield) lasts this long; the owner re-locks at the console in their base.
		LockSeconds = 60,
		-- New arrivals get a free lock so nobody is raided while loading in.
		JoinGraceSeconds = 90,
		-- Seconds to hold the Steal prompt (gives the owner a chance to react).
		StealHoldSeconds = 1.2,
		StealMaxDistance = 12,
		-- Carrying a stolen Starling is heavy: the thief can be chased down.
		CarrySpeedFactor = 0.62,
		-- Players with fewer Starlings cannot be raided (protects beginners).
		MinVictimStarlings = 2,
	}),

	Hazards = table.freeze({
		LavaDamagePerSecond = 25,
		-- Characters below this height fell off the floating island and respawn (HazardService).
		-- Must stay below every walkable surface (checked by HazardRules.spec).
		VoidKillHeight = -110,
		-- Players.RespawnTime: a fall or a lava death should not keep you staring at the void.
		RespawnSeconds = 3,
		-- While standing in lava, the "get out" warning toast repeats at most this often.
		BurnNoticeSeconds = 4,
	}),

	-- Bright cartoon afternoon (style sheet biomes): the old violet dusk made every zone dark and
	-- muddy. The dusk now only comes with a comet (client SkyMood).
	World = table.freeze({
		ClockTime = 15,
		Brightness = 3,
		Ambient = Color3.fromRGB(120, 110, 150),
		OutdoorAmbient = Color3.fromRGB(175, 165, 205),
		FogColor = Color3.fromRGB(120, 92, 200),
		AtmosphereColor = Color3.fromRGB(205, 220, 255),
		AtmosphereDecay = Color3.fromRGB(150, 170, 235),
		StarCount = 4000,
		-- Comet dusk (SkyMood): sunset light, violet haze, stars coming out.
		DuskClockTime = 18.3,
		DuskAtmosphereColor = Color3.fromRGB(214, 160, 255),
		DuskAtmosphereDecay = Color3.fromRGB(120, 70, 200),
		-- Sways the animated grass (Terrain.Decoration, set in the project files).
		Wind = Vector3.new(6, 0, 3),
		-- Soft pink-white clouds (Terrain.Clouds).
		CloudCover = 0.5,
		CloudDensity = 0.45,
		CloudColor = Color3.fromRGB(255, 236, 255),
	}),
}

return table.freeze(GameConfig)
