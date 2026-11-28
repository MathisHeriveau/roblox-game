--!strict
--[[
	PetFollow: your best Starling floats at your shoulder and follows you, for everyone to see.
]]

local StarterPlayer = game:GetService("StarterPlayer")

local PetFollow = require(StarterPlayer.StarterPlayerScripts.Client.Effects.PetFollow)

return function()
	describe("PetFollow", function()
		it("hovers behind the character's right shoulder, facing where it faces, bobbing", function()
			local root = CFrame.new(10, 3, 20)
			local a = PetFollow.target(root, 0)
			local b = PetFollow.target(root, 0.8)
			local local1 = root:PointToObjectSpace(a.Position)
			expect(local1.X > 1).to.equal(true) -- right
			expect(local1.Z > 1).to.equal(true) -- behind (the character faces -Z)
			expect(local1.Y > 0).to.equal(true) -- above the root
			expect(math.abs(a.Position.Y - b.Position.Y) > 0.05).to.equal(true)
			expect(a.LookVector:Dot(root.LookVector) > 0.99).to.equal(true)
		end)

		it("glides towards the target, framerate independent", function()
			local from = CFrame.new(0, 0, 0)
			local target = CFrame.new(4, 0, 0)
			local once = PetFollow.step(from, target, 1 / 30)
			local twice = PetFollow.step(PetFollow.step(from, target, 1 / 60), target, 1 / 60)
			expect(once.Position.X > 0 and once.Position.X < 4).to.equal(true)
			expect(math.abs(once.Position.X - twice.Position.X) < 0.01).to.equal(true)
		end)

		it("jumps straight to the target after a teleport or a respawn", function()
			local snapped = PetFollow.step(CFrame.new(0, 0, 0), CFrame.new(300, 0, 0), 1 / 60)
			expect(snapped.Position.X).to.equal(300)
		end)
	end)
end
