--!strict
--[[
	Integration: MovementService's envelope over a real character tree (engine glue, headless).
	Regression (security review 2026-11-28): a new character's envelope must start where the
	server spawned it. Seeding it from the first position the client reports trusted a teleport
	made right after a reset: one free teleport per respawn (3 s).
]]

local ServerScriptService = game:GetService("ServerScriptService")

local MovementService = require(ServerScriptService.Server.Services.MovementService)

local function spawnCharacter(player: Player, at: Vector3): BasePart
	local model = Instance.new("Model")
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.CFrame = CFrame.new(at)
	root.Parent = model
	local humanoid = Instance.new("Humanoid")
	humanoid.WalkSpeed = 16
	humanoid.Parent = model
	player.Character = model
	-- What CharacterAdded does on the server, while the character is still at its spawn.
	MovementService.onCharacter(player, model)
	return root
end

return function()
	describe("MovementService", function()
		local player: Player

		beforeEach(function()
			player = Instance.new("Player")
			-- Read by the "untrusted movement" log line (Lune has no default for it).
			local writable: any = player
			writable.UserId = 1234
		end)

		afterEach(function()
			MovementService.reset(player)
			if player.Character then
				player.Character:Destroy()
			end
			player:Destroy()
		end)

		it("does not trust a teleport made right after a respawn", function()
			local root = spawnCharacter(player, Vector3.new(0, 3, 0))
			-- The client moves its fresh character 400 studs before the server's next check.
			root.CFrame = CFrame.new(400, 3, 0)
			expect(MovementService.verify(player)).to.equal(false)
		end)

		it("trusts honest movement away from the spawn", function()
			local root = spawnCharacter(player, Vector3.new(0, 3, 0))
			root.CFrame = CFrame.new(3, 3, 0)
			expect(MovementService.verify(player)).to.equal(true)
		end)

		it("starts over at the new spawn on the next character", function()
			spawnCharacter(player, Vector3.new(0, 3, 0))
			local root = spawnCharacter(player, Vector3.new(250, 3, 0))
			-- Respawning far away (another spawn point) is the server's doing: trusted.
			root.CFrame = CFrame.new(251, 3, 0)
			expect(MovementService.verify(player)).to.equal(true)
		end)

		it("starts at the player's spawn point when the character is not on it yet", function()
			local spawn = Instance.new("SpawnLocation")
			spawn.CFrame = CFrame.new(120, 1, -40)
			player.RespawnLocation = spawn
			-- CharacterAdded before the engine moved the character: still at the origin.
			local root = spawnCharacter(player, Vector3.new(0, 3, 0))
			root.CFrame = CFrame.new(121, 4, -40)
			expect(MovementService.verify(player)).to.equal(true)
			spawn:Destroy()
		end)

		it("trusts nothing without a character", function()
			expect(MovementService.verify(player)).to.equal(false)
		end)
	end)
end
