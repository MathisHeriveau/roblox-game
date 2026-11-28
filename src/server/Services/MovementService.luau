--!strict
--[[
	MovementService — keeps every player's movement envelope (Systems/Movement/MovementRules) and
	tells the gameplay services whether a player's current position can be trusted.

	Characters are simulated by their own client, so speed, teleport and fly hacks move them
	anywhere. Rewards that depend on where a player stands (shard pickups and deliveries, steals,
	bumps) ask `MovementService.verify(player)` first: an untrusted player simply cannot act until
	an honest trip could have brought them there. Nobody is kicked or punished, so a rare false
	positive (a physics fling) only delays a pickup by a moment. Rejections are logged (rate
	limited) for monitoring.

	API (server only):
	  MovementService.verify(player) -> boolean     steps the envelope now; true when trusted
	  MovementService.grant(player, studs, seconds)  extra distance for a server-caused push
	  MovementService.reset(player)                  forget the envelope (server teleports)
	  MovementService.onCharacter(player, character) starts the envelope at the server's spawn

	Every new character's envelope starts where the SERVER spawned it, before its client can move
	it: seeding from the first reported position would trust a teleport made right after a reset
	(one free teleport per respawn).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Log = require(ReplicatedStorage.Shared.Utils.Log)
local Server = ServerScriptService.Server
local MapService = require(Server.Services.MapService)
local MovementRules = require(Server.Systems.Movement.MovementRules)
local ServerConfig = require(Server.ServerConfig)

local log = Log.scope("MovementService")

-- Seconds between two "untrusted" log lines for the same player.
local LOG_INTERVAL = 30

local MovementService = {
	name = "MovementService",
}

local tracks: { [Player]: MovementRules.Track } = {}
local lastLogged: { [Player]: number } = {}
local pads: { MovementRules.Pad } = {}

local function rootOf(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	if character == nil then
		return nil, nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil, character:FindFirstChildOfClass("Humanoid")
end

function MovementService.verify(player: Player): boolean
	local root, humanoid = rootOf(player)
	if root == nil or humanoid == nil then
		return false
	end
	local now = os.clock()
	local position = root.CFrame.Position
	local track = tracks[player]
	if track == nil then
		tracks[player] = MovementRules.new(position.X, position.Z, now)
		return true
	end
	-- Server-side WalkSpeed: what the server set (upgrades, carried shards, boosts), never the
	-- client's own value.
	local updated = MovementRules.step(track, position.X, position.Z, now, humanoid.WalkSpeed, pads)
	tracks[player] = updated
	if not updated.trusted and track.trusted then
		local last = lastLogged[player]
		if last == nil or now - last >= LOG_INTERVAL then
			lastLogged[player] = now
			local gap = math.floor(math.sqrt((position.X - updated.x) ^ 2 + (position.Z - updated.z) ^ 2))
			log:warn(`untrusted movement by {player.UserId}: {gap} studs from the last trusted point`)
		end
	end
	return updated.trusted
end

function MovementService.grant(player: Player, studs: number, seconds: number)
	local track = tracks[player]
	if track then
		tracks[player] = MovementRules.grant(track, studs, os.clock(), seconds)
	end
end

function MovementService.reset(player: Player)
	tracks[player] = nil
end

function MovementService.onCharacter(player: Player, character: Model)
	tracks[player] = nil
	-- Where the server spawns it: the player's spawn point (BaseService sets it), else where the
	-- character stands now (CharacterAdded can fire before the engine moves it to its spawn).
	local spawn = player.RespawnLocation
	local root = character:FindFirstChild("HumanoidRootPart")
	local position = if spawn
		then spawn.CFrame.Position
		elseif root and root:IsA("BasePart") then root.CFrame.Position
		else nil
	if position then
		tracks[player] = MovementRules.new(position.X, position.Z, os.clock())
	end
end

function MovementService.init(_self: any)
	for _, jump in MapService.getLayout().jumpPads do
		table.insert(pads, MovementRules.padFromLayout(jump))
	end
end

function MovementService.start(_self: any)
	local function watch(player: Player)
		-- Every new character starts a new envelope at its (server-side) spawn.
		player.CharacterAdded:Connect(function(character)
			MovementService.onCharacter(player, character)
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		tracks[player] = nil
		lastLogged[player] = nil
	end)
	-- Follow everyone continuously, not only when they try to act.
	while true do
		task.wait(ServerConfig.Gameplay.ShardTickSeconds)
		for _, player in Players:GetPlayers() do
			MovementService.verify(player)
		end
	end
end

return MovementService
