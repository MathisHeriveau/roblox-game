--!strict
--[[
	BumpService — the playful PvP: bump a nearby carrier to make them drop their top shard.

	The client only says "bump" (no target, no position). The server picks the nearest valid
	carrier in range (ShardRules.bumpTarget), enforces the attacker cooldown, the victim's
	immunity and the safe zones (bases), then drops the shard and asks the victim's client to
	apply the knockback (characters are physically owned by their client). The victim gets an
	escape boost: a short speed burst with a visible trail, lasting as long as their immunity.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local Guard = require(ReplicatedStorage.Shared.Utils.Guard)
local Server = ServerScriptService.Server
local BaseService = require(Server.Services.BaseService)
local CharacterService = require(Server.Services.CharacterService)
local MovementService = require(Server.Services.MovementService)
local Notifier = require(Server.Systems.Notifier)
local PlayerDataService = require(Server.Services.PlayerDataService)
local RaidService = require(Server.Services.RaidService)
local ServerConfig = require(Server.ServerConfig)
local ServerNet = require(Server.Systems.ServerNet)
local ShardRules = require(Server.Systems.Shards.ShardRules)
local ShardService = require(Server.Services.ShardService)

local bump = GameConfig.Bump
-- The knockback (client-applied) throws the victim ~25 studs: MovementService allows this much
-- extra distance for this long, so the victim's own movement checks keep trusting them.
local KNOCKBACK_STUDS = 40
local KNOCKBACK_SECONDS = 3

local BumpService = {
	name = "BumpService",
}

local lastBumpAt: { [Player]: number } = {}
local immuneUntil: { [number]: number } = {}

local function rootOf(player: Player): (BasePart?, boolean)
	local character = player.Character
	if character == nil then
		return nil, false
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local alive = humanoid ~= nil and humanoid.Health > 0
	return if root and root:IsA("BasePart") then root else nil, alive
end

-- A short white-to-cyan trail behind a boosted character (replicated: everyone sees the escape).
local function addEscapeTrail(root: BasePart, seconds: number)
	local top = Instance.new("Attachment")
	top.Name = "EscapeTrailTop"
	top.Position = Vector3.new(0, 1, 0)
	local bottom = Instance.new("Attachment")
	bottom.Name = "EscapeTrailBottom"
	bottom.Position = Vector3.new(0, -1.2, 0)
	local trail = Instance.new("Trail")
	trail.Name = "EscapeTrail"
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = 0.35
	trail.LightEmission = 0.8
	trail.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(120, 220, 255))
	trail.Transparency = NumberSequence.new(0.2, 1)
	top.Parent = root
	bottom.Parent = root
	trail.Parent = root
	Debris:AddItem(trail, seconds)
	Debris:AddItem(top, seconds + 0.5)
	Debris:AddItem(bottom, seconds + 0.5)
end

local function onBump(attacker: Player)
	local now = os.clock()
	local attackerRoot, attackerAlive = rootOf(attacker)
	if
		attackerRoot == nil or not ShardRules.canBump(lastBumpAt[attacker], now, bump.CooldownSeconds, attackerAlive)
	then
		return
	end
	-- No teleport-bumps: the attacker's position must be one they could have walked to.
	if not MovementService.verify(attacker) then
		return
	end

	local candidates: { ShardRules.BumpCandidate } = {}
	local rootsByUserId: { [number]: BasePart } = {}
	for _, other in Players:GetPlayers() do
		local root, alive = rootOf(other)
		if root then
			rootsByUserId[other.UserId] = root
			table.insert(candidates, {
				userId = other.UserId,
				position = root.Position,
				alive = alive,
				-- A thief carrying a stolen Starling counts as a carrier.
				carrying = ShardService.getCarryCount(other) + (if RaidService.isCarrying(other) then 1 else 0),
				immuneUntil = immuneUntil[other.UserId] or 0,
				inSafeZone = BaseService.isInAnyPlot(root.Position),
			})
		end
	end

	local targetId = ShardRules.bumpTarget(attacker.UserId, attackerRoot.Position, candidates, now, bump.Range)
	local target = if targetId then Players:GetPlayerByUserId(targetId) else nil
	local targetRoot = if targetId then rootsByUserId[targetId] else nil
	if target == nil or targetRoot == nil then
		-- A miss only costs a short cooldown.
		lastBumpAt[attacker] = now - bump.CooldownSeconds + 0.4
		return
	end

	lastBumpAt[attacker] = now
	immuneUntil[target.UserId] = now + bump.ImmunitySeconds

	local flat = (targetRoot.Position - attackerRoot.Position) * Vector3.new(1, 0, 1)
	local direction = if flat.Magnitude > 0.05 then flat.Unit else attackerRoot.CFrame.LookVector
	local stoppedThief = RaidService.isCarrying(target)
	if stoppedThief then
		RaidService.recover(target, attacker)
	else
		ShardService.dropTop(target, targetRoot.Position + direction * 3, target.UserId)
	end

	MovementService.grant(target, KNOCKBACK_STUDS, KNOCKBACK_SECONDS)
	ServerNet.fireClient("Knockback", target, direction)
	-- Escape boost: the victim gets a short speed burst (and a trail everyone sees) to get away.
	CharacterService.boost(target, "escape", bump.EscapeBoostFactor, bump.EscapeBoostSeconds)
	addEscapeTrail(targetRoot, bump.EscapeBoostSeconds)
	ServerNet.fireAllClients("WorldEvent", { kind = "bump", position = targetRoot.Position })
	PlayerDataService.update(attacker, function(draft)
		draft.stats.bumpsLanded += 1
	end)
	if stoppedThief then
		Notifier.send(attacker, `🛡️ You stopped {target.DisplayName}'s raid!`, "success")
	else
		Notifier.send(attacker, `💥 You bumped {target.DisplayName}!`, "success")
		Notifier.send(target, `💥 {attacker.DisplayName} bumped you: shard dropped! 💨 Run!`, "warning")
	end
end

function BumpService.init(_self: any)
	ServerNet.onEvent("RequestBump", {
		validate = Guard.tuple(),
		rateLimit = ServerConfig.Network.RequestBumpRateLimit,
	}, onBump)
end

function BumpService.start(_self: any)
	Players.PlayerRemoving:Connect(function(player)
		lastBumpAt[player] = nil
		immuneUntil[player.UserId] = nil
	end)
end

return BumpService
