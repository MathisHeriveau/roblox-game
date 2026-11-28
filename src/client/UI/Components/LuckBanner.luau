--!strict
--[[
	LuckBanner — the ⚡ LUCKY STORM banner in the HUD's top column: gold while the storm is on
	("x2 LUCK · 2:14 left"), a calmer navy "coming" version in the minute before it, so players
	gather for it. Hidden otherwise (a hidden item takes no space in the column).

	API: LuckBanner.new() -> LuckBanner
	     banner.show(title, subtitle, active)   banner.hide()
]]

local Create = require(script.Parent.Parent.Create)
local Theme = require(script.Parent.Parent.Theme)

export type LuckBanner = {
	root: Frame,
	show: (title: string, subtitle: string, active: boolean) -> (),
	hide: () -> (),
}

local LuckBanner = {}

function LuckBanner.new(): LuckBanner
	local icon = Create("TextLabel", {
		Name = "Icon",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 6),
		Size = UDim2.fromOffset(60, 60),
		Font = Theme.Font.Body,
		Text = "⚡",
		TextScaled = true,
	})
	local title = Create("TextLabel", {
		Name = "Title",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(74, 6),
		Size = UDim2.new(1, -84, 0.55, -6),
		Font = Theme.Font.Title,
		Text = "",
		TextColor3 = Theme.Color.Text,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		RichText = false,
	}) :: TextLabel
	Theme.textOutline(title, 3)
	local subtitle = Create("TextLabel", {
		Name = "Subtitle",
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 74, 0.55, 0),
		Size = UDim2.new(1, -84, 0.45, -6),
		Font = Theme.Font.Body,
		Text = "",
		TextColor3 = Theme.Color.Text,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		RichText = false,
	}) :: TextLabel
	Theme.textOutline(subtitle, 2)

	local root = Create("Frame", {
		Name = "LuckBanner",
		Size = UDim2.fromOffset(420, 72),
		BackgroundColor3 = Color3.new(1, 1, 1),
		Visible = false,
	}, { icon, title, subtitle }) :: Frame
	Theme.corner(root, 20)
	Theme.border(root, 4)
	local gradient = Theme.gradient(root, Theme.Color.Gold, Theme.Color.GoldDark)
	gradient.Name = "Fill"

	return {
		root = root,
		show = function(titleText: string, subtitleText: string, active: boolean)
			title.Text = titleText
			subtitle.Text = subtitleText
			gradient.Color = if active
				then ColorSequence.new(Theme.Color.Gold, Theme.Color.GoldDark)
				else ColorSequence.new(Theme.Color.Navy, Theme.Color.NavyDark)
			root:SetAttribute("Active", active)
			root.Visible = true
		end,
		hide = function()
			root.Visible = false
		end,
	}
end

return table.freeze(LuckBanner)
