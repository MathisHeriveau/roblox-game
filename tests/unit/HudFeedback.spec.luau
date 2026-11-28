--!strict
--[[
	HudFeedback: which HUD celebrations a state change deserves.
	Playtest 2026-11-28: levelling up and earning coins happened in silence.
]]

local StarterPlayer = game:GetService("StarterPlayer")

local HudFeedback = require(StarterPlayer.StarterPlayerScripts.Client.Hud.HudFeedback)

return function()
	describe("HudFeedback.compare", function()
		it("never celebrates the first state of a session", function()
			local feedback = HudFeedback.compare(nil, { level = 7, coins = 5000 })
			expect(feedback.levelUp).to.equal(nil)
			expect(feedback.coinsGained).to.equal(0)
		end)

		it("reports a level up with the new level", function()
			local feedback = HudFeedback.compare({ level = 2, coins = 10 }, { level = 3, coins = 10 })
			expect(feedback.levelUp).to.equal(3)
		end)

		it("reports several levels at once as the last one", function()
			expect(HudFeedback.compare({ level = 2, coins = 0 }, { level = 5, coins = 0 }).levelUp).to.equal(5)
		end)

		it("stays quiet on the same level", function()
			expect(HudFeedback.compare({ level = 4, coins = 0 }, { level = 4, coins = 0 }).levelUp).to.equal(nil)
		end)

		it("counts only coins gained, never spent", function()
			expect(HudFeedback.compare({ level = 1, coins = 100 }, { level = 1, coins = 250 }).coinsGained).to.equal(
				150
			)
			expect(HudFeedback.compare({ level = 1, coins = 250 }, { level = 1, coins = 50 }).coinsGained).to.equal(0)
		end)

		it("counts new Starlings at home (playtest: hatching was only a toast)", function()
			local gained = HudFeedback.compare(
				{ level = 1, coins = 0, starlings = 2 },
				{ level = 1, coins = 0, starlings = 3 }
			)
			expect(gained.starlingsGained).to.equal(1)
			-- A rebirth or a raid empties pedestals silently.
			local lost = HudFeedback.compare(
				{ level = 9, coins = 0, starlings = 6 },
				{ level = 1, coins = 0, starlings = 0 }
			)
			expect(lost.starlingsGained).to.equal(0)
			-- Callers that do not track Starlings never get a celebration.
			expect(HudFeedback.compare({ level = 1, coins = 0 }, { level = 1, coins = 0 }).starlingsGained).to.equal(0)
		end)

		it("celebrates a rebirth with its new count (playtest: only a toast)", function()
			local feedback = HudFeedback.compare(
				{ level = 30, coins = 2e6, rebirths = 0 },
				{ level = 1, coins = 0, rebirths = 1 }
			)
			expect(feedback.rebirth).to.equal(1)
			expect(
				HudFeedback.compare({ level = 3, coins = 0, rebirths = 2 }, { level = 4, coins = 0, rebirths = 2 }).rebirth
			).to.equal(nil)
			expect(HudFeedback.compare(nil, { level = 1, coins = 0, rebirths = 5 }).rebirth).to.equal(nil)
		end)

		it("does not celebrate the level reset of a rebirth", function()
			expect(HudFeedback.compare({ level = 30, coins = 2e6 }, { level = 1, coins = 0 }).levelUp).to.equal(nil)
		end)
	end)
end
