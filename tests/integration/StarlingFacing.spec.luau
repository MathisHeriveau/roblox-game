--!strict
--[[
	The generated Starling meshes must face -Z: StarlingBuilder's front (its Part Starlings), the
	pedestal anchors' look direction and the Index camera's side.
	Studio playtest 2026-11-28: the first export had the face on +Z; tools/models/starling.py now
	exports it turned (luau_mesh turn=180, FBX forward Z).
]]

local ServerScriptService = game:GetService("ServerScriptService")

local StarlingData = require(ServerScriptService.Server.Systems.Meshes.Data.Starling) :: { any }

local function centreOf(name: string): Vector3
	for _, piece in StarlingData do
		if piece.name == name then
			return Vector3.new(piece.centre[1], piece.centre[2], piece.centre[3])
		end
	end
	error(`no {name} piece in the Starling data`)
end

return function()
	describe("generated Starling facing", function()
		it("puts the eyes and the mouth on the front (-Z) of the body", function()
			local body = centreOf("Body")
			for _, name in { "EyeL", "EyeR", "Mouth", "CheekL", "CheekR" } do
				expect((centreOf(name) - body).Z < -0.3).to.equal(true)
			end
		end)

		it("keeps the crown and halo on top and the wings behind the face", function()
			local body = centreOf("Body")
			expect(centreOf("Crown").Y > body.Y + 1).to.equal(true)
			expect(centreOf("Halo").Y > body.Y + 1).to.equal(true)
			expect((centreOf("WingL") - body).Z > (centreOf("EyeL") - body).Z).to.equal(true)
		end)
	end)
end
