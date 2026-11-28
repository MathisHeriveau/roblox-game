--!strict
--[[
	HatchReveal: the Instance tree of the hatch moment (animated by HatchController).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")

local HatchHype = require(ReplicatedStorage.Shared.Game.HatchHype)
local HatchReveal = require(StarterPlayer.StarterPlayerScripts.Client.UI.Components.HatchReveal)

local GOLD = Color3.fromRGB(243, 156, 18)

local function countConfetti(view: HatchReveal.HatchReveal): number
	return #view.confetti:GetChildren()
end

return function()
	describe("HatchReveal", function()
		it("builds a quick card for a common: no dim, no rays, nothing blocks play", function()
			local view = HatchReveal.new({
				reveal = HatchHype.reveal(1, false),
				color = GOLD,
				subtitle = "+1/s",
				shiny = false,
			})
			expect(view.title.Text).to.equal("COMMON!")
			expect(view.subtitle.Text).to.equal("+1/s")
			expect(view.dim).to.equal(nil)
			expect(view.rays).to.equal(nil)
			expect(view.root:FindFirstChildWhichIsA("GuiButton", true)).to.equal(nil)
			expect(countConfetti(view)).to.equal(HatchHype.reveal(1, false).confetti)
			view.root:Destroy()
		end)

		it("fills the screen for a Legendary: dim to tap through, rays, big title in its colour", function()
			local reveal = HatchHype.reveal(4, false)
			local view = HatchReveal.new({ reveal = reveal, color = GOLD, subtitle = "+120/s", shiny = false })
			expect(view.dim ~= nil).to.equal(true)
			expect((view.dim :: any):IsA("TextButton")).to.equal(true)
			expect(view.rays ~= nil).to.equal(true)
			expect(#(view.rays :: Frame):GetChildren() >= 8).to.equal(true)
			expect(view.title.Text).to.equal("LEGENDARY!")
			expect(view.title.TextColor3).to.equal(GOLD)
			expect(view.title.RichText).to.equal(false)
			expect(countConfetti(view)).to.equal(reveal.confetti)
			view.root:Destroy()
		end)

		it("puts a rainbow on a shiny title", function()
			local view = HatchReveal.new({
				reveal = HatchHype.reveal(3, true),
				color = GOLD,
				subtitle = "",
				shiny = true,
			})
			expect(view.title:FindFirstChild("Rainbow") ~= nil).to.equal(true)
			view.root:Destroy()
		end)

		it("hosts the 3D Starling it is given", function()
			local viewport = Instance.new("ViewportFrame")
			local view = HatchReveal.new({
				reveal = HatchHype.reveal(2, false),
				color = GOLD,
				subtitle = "",
				shiny = false,
				viewport = viewport,
			})
			expect(viewport.Parent).to.equal(view.card)
			view.root:Destroy()
		end)
	end)
end
