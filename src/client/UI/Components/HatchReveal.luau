--!strict
--[[
	HatchReveal — the Instance tree of the hatch moment: the Starling in 3D on a card, its rarity in
	giant letters ("LEGENDARY!"), a subtitle, confetti and, from tier 2 (HatchHype), a dimmed
	screen with light rays behind. Built still; HatchController animates it (pop, spin, burst).

	Tier 1 is a small card high on the screen with nothing clickable: commons are most hatches and
	must never stop play. From tier 2 the dim is a full-screen button (tap to skip).

	API: HatchReveal.new(options) -> HatchReveal
	       options = { reveal, color, subtitle, shiny, viewport? }
	     fields: root, card, title, subtitle, confetti (holder), dim?, rays?, pop (card UIScale)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Create = require(script.Parent.Parent.Create)
local HatchHype = require(ReplicatedStorage.Shared.Game.HatchHype)
local Theme = require(script.Parent.Parent.Theme)

export type Options = {
	reveal: HatchHype.Reveal,
	color: Color3,
	subtitle: string,
	shiny: boolean,
	viewport: ViewportFrame?,
}

export type HatchReveal = {
	root: Frame,
	card: Frame,
	title: TextLabel,
	subtitle: TextLabel,
	confetti: Frame,
	dim: TextButton?,
	rays: Frame?,
	pop: UIScale,
}

local RAY_COUNT = 12
local CONFETTI_COLORS = {
	Color3.fromRGB(255, 217, 102),
	Color3.fromRGB(0, 180, 255),
	Color3.fromRGB(255, 107, 255),
	Color3.fromRGB(0, 230, 118),
	Color3.fromRGB(255, 255, 255),
}
local RAINBOW = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 90, 90)),
	ColorSequenceKeypoint.new(0.25, Color3.fromRGB(255, 220, 80)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(90, 255, 140)),
	ColorSequenceKeypoint.new(0.75, Color3.fromRGB(80, 190, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(230, 110, 255)),
})

local HatchReveal = {}

-- A starburst: bars through the centre (a GuiObject rotates around its own centre), bright in the
-- middle and fading towards both tips.
local function buildRays(color: Color3): Frame
	local rays = Create("Frame", {
		Name = "Rays",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1.5, 1.5),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundTransparency = 1,
	}) :: Frame
	for index = 1, RAY_COUNT do
		local ray = Create("Frame", {
			Name = `Ray{index}`,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.07, 1),
			Rotation = (index - 1) * 180 / RAY_COUNT,
			BackgroundColor3 = color,
			BorderSizePixel = 0,
		})
		Create("UIGradient", {
			Rotation = 90,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.5, 0.35),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}).Parent =
			ray
		ray.Parent = rays
	end
	return rays
end

function HatchReveal.new(options: Options): HatchReveal
	local reveal = options.reveal
	local big = reveal.tier >= 2

	local root = Create("Frame", {
		Name = "HatchReveal",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	}) :: Frame

	local dim: TextButton? = nil
	local rays: Frame? = nil
	if big then
		local button = Create("TextButton", {
			Name = "Dim",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0.45,
			AutoButtonColor = false,
			Text = "",
			ZIndex = 1,
		}) :: TextButton
		button.Parent = root
		dim = button
		local burst = buildRays(options.color)
		burst.ZIndex = 2
		burst.Parent = root
		rays = burst
	end

	local card = Create("Frame", {
		Name = "Card",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = if big then UDim2.fromScale(0.5, 0.46) else UDim2.fromScale(0.5, 0.3),
		Size = if big then UDim2.fromOffset(560, 470) else UDim2.fromOffset(300, 250),
		BackgroundTransparency = 1,
		ZIndex = 3,
	}) :: Frame
	local pop = Instance.new("UIScale")
	pop.Name = "Pop"
	pop.Parent = card

	local viewport = options.viewport
	if viewport then
		viewport.AnchorPoint = Vector2.new(0.5, 0)
		viewport.Position = UDim2.fromScale(0.5, 0)
		viewport.Size = UDim2.fromScale(0.7, 0.66)
		viewport.ZIndex = 3
		viewport.Parent = card
	end

	local title = Create("TextLabel", {
		Name = "Title",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.64),
		Size = UDim2.fromScale(1, 0.22),
		BackgroundTransparency = 1,
		Font = Theme.Font.Title,
		Text = reveal.title,
		TextColor3 = options.color,
		TextScaled = true,
		RichText = false,
		ZIndex = 4,
	}) :: TextLabel
	Theme.textOutline(title, if big then 4 else 3)
	if options.shiny then
		-- A gradient over a solid colour tints it: white text takes the rainbow as is.
		title.TextColor3 = Color3.new(1, 1, 1)
		Create("UIGradient", { Name = "Rainbow", Color = RAINBOW }).Parent = title
	end
	title.Parent = card

	local subtitle = Create("TextLabel", {
		Name = "Subtitle",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.87),
		Size = UDim2.fromScale(1, 0.1),
		BackgroundTransparency = 1,
		Font = Theme.Font.Title,
		Text = options.subtitle,
		TextColor3 = Theme.Color.Text,
		TextScaled = true,
		RichText = false,
		ZIndex = 4,
	}) :: TextLabel
	Theme.textOutline(subtitle, 2)
	subtitle.Parent = card

	-- Pieces start on the card's centre; the controller throws them outwards.
	local confetti = Create("Frame", {
		Name = "Confetti",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 5,
	}) :: Frame
	for index = 1, reveal.confetti do
		Create("Frame", {
			Name = "Piece",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = card.Position,
			Size = UDim2.fromOffset(if index % 3 == 0 then 14 else 9, if index % 2 == 0 then 18 else 10),
			BackgroundColor3 = if index % 4 == 0 then options.color else CONFETTI_COLORS[index % #CONFETTI_COLORS + 1],
			BorderSizePixel = 0,
			Rotation = (index * 47) % 360,
			ZIndex = 5,
		}).Parent =
			confetti
	end

	card.Parent = root
	confetti.Parent = root
	return {
		root = root,
		card = card,
		title = title,
		subtitle = subtitle,
		confetti = confetti,
		dim = dim,
		rays = rays,
		pop = pop,
	}
end

return table.freeze(HatchReveal)
