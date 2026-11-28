--!strict
--[[
	SkyEventService — the heartbeat of Comet Raiders: meteor showers and comets.

	  - At boot a handful of shards are scattered so the island is never empty.
	  - A player who never delivered a shard gets a welcome drop: a few commons fall in the
	    meadow right outside their base (SkySchedule.starterImpacts).
	  - Every MeteorIntervalSeconds a shower drops shards across the zones (more players = more).
	  - Every CometIntervalSeconds a comet is announced CometWarningSeconds ahead (banner + target
	    marker for everyone), then crashes and leaves a rare comet core plus scattered shards.
	  - Every LuckIntervalSeconds a ⚡ LUCKY STORM (Game/Luck) gives LuckDurationSeconds of better
	    odds and faster showers to the whole server.

	Timings are replicated as Workspace attributes (NextMeteorAt / NextCometAt, LuckStartsAt /
	LuckEndsAt, in server time) so
	clients show countdowns without extra traffic. Visual effects are cosmetic WorldEvents.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local Log = require(ReplicatedStorage.Shared.Utils.Log)
local Luck = require(ReplicatedStorage.Shared.Game.Luck)
local Prng = require(ReplicatedStorage.Shared.Utils.Prng)
local Zones = require(ReplicatedStorage.Shared.Config.Zones)
local Server = ServerScriptService.Server
local BaseService = require(Server.Services.BaseService)
local MapService = require(Server.Services.MapService)
local Notifier = require(Server.Systems.Notifier)
local PlayerDataService = require(Server.Services.PlayerDataService)
local ServerNet = require(Server.Systems.ServerNet)
local ShardService = require(Server.Services.ShardService)
local SkySchedule = require(Server.Systems.Shards.SkySchedule)

local events = GameConfig.Events
local log = Log.scope("SkyEventService")

local SkyEventService = {
	name = "SkyEventService",
}

-- Runtime randomness differs per server (the island layout itself stays seeded).
local rng = Prng.new(os.time() + math.floor(os.clock() * 1000))

local function serverNow(): number
	return Workspace:GetServerTimeNow()
end

local function tilePosition(impact: SkySchedule.Impact): Vector3
	return Vector3.new(impact.tile.x, impact.tile.height, impact.tile.z)
end

local luckStartsAt, luckEndsAt = 0, 0

-- The ⚡ LUCKY STORM multiplier right now (1 outside a storm).
local function luckNow(): number
	local now = serverNow()
	return if now >= luckStartsAt and now < luckEndsAt then events.LuckMultiplier else 1
end

local function launchMeteors(count: number, delay: number)
	local impacts = SkySchedule.meteorImpacts(rng, MapService.getLayout(), count, ShardService.isTileFree, luckNow())
	local payload = {}
	for _, impact in impacts do
		if ShardService.spawnAt(impact.tile, impact.rarity, impact.shiny, false, delay) then
			table.insert(payload, { position = tilePosition(impact), rarity = impact.rarity })
		end
	end
	if delay > 0 and #payload > 0 then
		ServerNet.fireAllClients("WorldEvent", { kind = "meteors", impacts = payload, impactAt = serverNow() + delay })
	end
end

-- New players: their first shards fall right outside their base (only the newcomer sees the
-- meteors; everyone can see and grab the shards once they land).
local function welcomeDrop(player: Player)
	local refs = BaseService.getPlot(player)
	if refs == nil or player.Parent ~= Players then
		return
	end
	local impacts = SkySchedule.starterImpacts(
		MapService.getLayout(),
		refs.plot.x,
		refs.plot.z,
		events.StarterShards,
		events.StarterMinDistance,
		events.StarterSpacing,
		ShardService.isTileFree
	)
	local payload = {}
	for _, impact in impacts do
		if ShardService.spawnAt(impact.tile, impact.rarity, impact.shiny, false, events.ImpactDelaySeconds) then
			table.insert(payload, { position = tilePosition(impact), rarity = impact.rarity })
		end
	end
	if #payload > 0 then
		ServerNet.fireClient(
			"WorldEvent",
			player,
			{ kind = "meteors", impacts = payload, impactAt = serverNow() + events.ImpactDelaySeconds }
		)
	end
end

function SkyEventService.init(_self: any)
	-- Everything happens in start(): shards need the running ShardService loop.
end

function SkyEventService.start(_self: any)
	launchMeteors(events.InitialShards, 0)
	PlayerDataService.loaded:connect(function(player, data)
		if data.stats.shardsDelivered == 0 then
			task.delay(events.StarterDelaySeconds, welcomeDrop, player)
		end
	end)

	local nextMeteor = serverNow() + 20
	local nextComet = serverNow() + events.CometIntervalSeconds
	Workspace:SetAttribute("NextMeteorAt", nextMeteor)
	Workspace:SetAttribute("NextCometAt", nextComet)

	local pendingComet: { SkySchedule.Impact }? = nil
	local warned = false

	luckStartsAt, luckEndsAt = Luck.firstWindow(serverNow(), events)
	Workspace:SetAttribute("LuckStartsAt", luckStartsAt)
	Workspace:SetAttribute("LuckEndsAt", luckEndsAt)
	local luckAnnounced = false

	while true do
		task.wait(0.5)
		local now = serverNow()

		if not luckAnnounced and now >= luckStartsAt then
			luckAnnounced = true
			-- Showers come faster right away, not after the current wait.
			nextMeteor = math.min(nextMeteor, now + events.MeteorIntervalSeconds / events.LuckShowerSpeedup)
			Workspace:SetAttribute("NextMeteorAt", nextMeteor)
			ServerNet.fireAllClients("WorldEvent", { kind = "luck", endsAt = luckEndsAt })
			Notifier.broadcast(`⚡ LUCKY STORM! x{events.LuckMultiplier} luck and double meteor showers!`, "success")
		end
		if now >= luckEndsAt then
			luckStartsAt, luckEndsAt = Luck.nextWindow(luckStartsAt, events)
			luckAnnounced = false
			Workspace:SetAttribute("LuckStartsAt", luckStartsAt)
			Workspace:SetAttribute("LuckEndsAt", luckEndsAt)
		end

		if now >= nextMeteor then
			local count = SkySchedule.meteorCount(#Players:GetPlayers(), events)
			launchMeteors(count, events.ImpactDelaySeconds)
			local interval = if luckNow() > 1
				then events.MeteorIntervalSeconds / events.LuckShowerSpeedup
				else events.MeteorIntervalSeconds
			nextMeteor = now + interval
			Workspace:SetAttribute("NextMeteorAt", nextMeteor)
		end

		if not warned and now >= nextComet - events.CometWarningSeconds then
			warned = true
			local impacts =
				SkySchedule.cometImpacts(rng, MapService.getLayout(), events, ShardService.isTileFree, luckNow())
			if #impacts > 0 then
				pendingComet = impacts
				local core = impacts[1]
				local zone = Zones.get(math.max(1, core.tile.tier))
				ServerNet.fireAllClients("WorldEvent", {
					kind = "cometWarning",
					position = tilePosition(core),
					impactAt = nextComet,
					zoneName = zone.name,
					rarity = core.rarity,
				})
				Notifier.broadcast(`☄️ A comet is heading for {zone.name}!`, "warning")
				Workspace:SetAttribute("CometZone", zone.name)
			else
				log:warn("no free tile for the comet")
			end
		end

		if now >= nextComet then
			local impacts = pendingComet
			if impacts then
				for _, impact in impacts do
					ShardService.spawnAt(impact.tile, impact.rarity, impact.shiny, impact.isComet, 0.1)
				end
				ServerNet.fireAllClients("WorldEvent", { kind = "cometImpact", position = tilePosition(impacts[1]) })
			end
			pendingComet = nil
			warned = false
			nextComet = now + events.CometIntervalSeconds
			Workspace:SetAttribute("NextCometAt", nextComet)
			Workspace:SetAttribute("CometZone", nil)
		end
	end
end

return SkyEventService
