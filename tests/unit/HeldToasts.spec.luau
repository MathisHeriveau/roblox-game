--!strict
--[[
	HeldToasts: toasts that arrive while the title screen shows wait for PLAY.
	Regression (2026-11-28): the title screen is drawn over the toasts and a toast lives 3.2 s, so
	"Your Starlings earned 💰… while you were away!" (sent as the data loads, during the title)
	expired unseen behind it.
]]

local StarterPlayer = game:GetService("StarterPlayer")

local HeldToasts = require(StarterPlayer.StarterPlayerScripts.Client.Hud.HeldToasts)

return function()
	describe("HeldToasts", function()
		it("gives back held toasts in arrival order, once", function()
			local held = HeldToasts.new(4)
			HeldToasts.hold(held, { text = "away", style = "coins" })
			HeldToasts.hold(held, { text = "drop", style = "info", rarity = 2 })
			local toasts = HeldToasts.take(held)
			expect(#toasts).to.equal(2)
			expect(toasts[1].text).to.equal("away")
			expect(toasts[2].text).to.equal("drop")
			expect(toasts[2].rarity).to.equal(2)
			expect(#HeldToasts.take(held)).to.equal(0)
		end)

		it("keeps only the newest ones, as the toast stack would", function()
			local held = HeldToasts.new(3)
			for index = 1, 10 do
				HeldToasts.hold(held, { text = `t{index}`, style = "info" })
			end
			local toasts = HeldToasts.take(held)
			expect(#toasts).to.equal(3)
			expect(toasts[1].text).to.equal("t8")
			expect(toasts[3].text).to.equal("t10")
		end)
	end)
end
