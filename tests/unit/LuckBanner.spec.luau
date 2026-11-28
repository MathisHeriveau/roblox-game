--!strict
local StarterPlayer = game:GetService("StarterPlayer")

local LuckBanner = require(StarterPlayer.StarterPlayerScripts.Client.UI.Components.LuckBanner)

return function()
	describe("LuckBanner", function()
		it("starts hidden, shows the storm gold and the warning navy, hides again", function()
			local banner = LuckBanner.new()
			expect(banner.root.Visible).to.equal(false)
			banner.show("LUCKY STORM!", "x2 LUCK · 2:14 left", true)
			expect(banner.root.Visible).to.equal(true)
			expect((banner.root:FindFirstChild("Title", true) :: TextLabel).Text).to.equal("LUCKY STORM!")
			expect((banner.root:FindFirstChild("Subtitle", true) :: TextLabel).Text).to.equal("x2 LUCK · 2:14 left")
			expect(banner.root:GetAttribute("Active")).to.equal(true)
			banner.show("LUCKY STORM SOON", "starts in 0:45", false)
			expect(banner.root:GetAttribute("Active")).to.equal(false)
			banner.hide()
			expect(banner.root.Visible).to.equal(false)
			banner.root:Destroy()
		end)
	end)
end
