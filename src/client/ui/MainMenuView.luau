--!strict
--[[
	MainMenuView.luau
	View controller for the Primary Main Menu Screen matching Design A:
	- Left stacked buttons (Start, Options, Credits, Exit)
	- Header with classification preheader, Title, and Tagline
	- Left-side subtle atmospheric vignette gradient for guaranteed high contrast
	- Zero-risk on-screen positioning and smooth transitions
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared", 15) or error("[UI] ReplicatedStorage.Shared not found")
local Constants = require(Shared:WaitForChild("Constants"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local Button = require(script.Parent:WaitForChild("Button"))

local MainMenuView = {}
MainMenuView.__index = MainMenuView

export type MainMenuViewCallbacks = {
	OnStart: () -> (),
	OnOptions: () -> (),
	OnCredits: () -> (),
	OnExit: () -> (),
}

export type MainMenuViewInstance = {
	Frame: Frame,
	Show: (self: MainMenuViewInstance) -> (),
	Hide: (self: MainMenuViewInstance) -> (),
	Destroy: (self: MainMenuViewInstance) -> (),
}

function MainMenuView.Create(parentGui: ScreenGui, callbacks: MainMenuViewCallbacks): MainMenuViewInstance
	-- Main Container Frame (Full screen)
	local frame = Instance.new("Frame")
	frame.Name = "MainMenuFrame"
	frame.Size = UDim2.fromScale(1, 1)
	frame.Position = UDim2.fromScale(0, 0)
	frame.BackgroundTransparency = 1
	frame.Visible = true
	frame.ZIndex = 10
	frame.Parent = parentGui

	-- Atmospheric Left Vignette (Ensures text is 100% visible and contrasty against any 3D backdrop)
	local leftVignette = Instance.new("Frame")
	leftVignette.Name = "LeftVignette"
	leftVignette.Size = UDim2.new(0.65, 0, 1, 0)
	leftVignette.Position = UDim2.new(0, 0, 0, 0)
	leftVignette.BackgroundColor3 = Constants.THEME.COLOR_BACKGROUND_DARK
	leftVignette.BackgroundTransparency = 0.35
	leftVignette.BorderSizePixel = 0
	leftVignette.ZIndex = 10
	leftVignette.Parent = frame

	local gradient = Instance.new("UIGradient")
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.5, 0.15),
		NumberSequenceKeypoint.new(0.85, 0.6),
		NumberSequenceKeypoint.new(1, 1),
	})
	gradient.Parent = leftVignette

	-- Content Margin Wrapper (Respects screen safe areas)
	local contentWrapper = Instance.new("Frame")
	contentWrapper.Name = "ContentWrapper"
	contentWrapper.Size = UDim2.fromScale(1, 1)
	contentWrapper.Position = UDim2.fromScale(0, 0)
	contentWrapper.BackgroundTransparency = 1
	contentWrapper.ZIndex = 11
	contentWrapper.Parent = frame
	Theme.CreatePadding(contentWrapper, 48, 48, 56, 56)

	-- Header Container (Top Left)
	local headerContainer = Instance.new("Frame")
	headerContainer.Name = "HeaderContainer"
	headerContainer.Size = UDim2.new(0.6, 0, 0, 140)
	headerContainer.Position = UDim2.new(0, 0, 0, 0)
	headerContainer.BackgroundTransparency = 1
	headerContainer.ZIndex = 12
	headerContainer.Parent = contentWrapper

	local headerLayout = Instance.new("UIListLayout")
	headerLayout.SortOrder = Enum.SortOrder.LayoutOrder
	headerLayout.Padding = UDim.new(0, 4)
	headerLayout.Parent = headerContainer

	-- 1. Preheader: CLASSIFIED // FIELD FILE
	local preheader = Instance.new("TextLabel")
	preheader.Name = "Preheader"
	preheader.LayoutOrder = 1
	preheader.Size = UDim2.new(1, 0, 0, 20)
	preheader.BackgroundTransparency = 1
	preheader.Font = Constants.THEME.FONT_PREHEADER
	preheader.TextSize = Constants.THEME.TEXT_SIZE_PREHEADER
	preheader.TextColor3 = Constants.THEME.COLOR_ACCENT
	preheader.TextXAlignment = Enum.TextXAlignment.Left
	preheader.Text = Constants.PREHEADER
	preheader.ZIndex = 12
	preheader.Parent = headerContainer

	-- 2. Title: [GAME TITLE]
	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.LayoutOrder = 2
	title.Size = UDim2.new(1, 0, 0, 64)
	title.BackgroundTransparency = 1
	title.Font = Constants.THEME.FONT_TITLE
	title.TextSize = Constants.THEME.TEXT_SIZE_TITLE
	title.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = Constants.GAME_TITLE
	title.ZIndex = 12
	title.Parent = headerContainer

	-- 3. Tagline: [TAGLINE]
	local tagline = Instance.new("TextLabel")
	tagline.Name = "Tagline"
	tagline.LayoutOrder = 3
	tagline.Size = UDim2.new(1, 0, 0, 24)
	tagline.BackgroundTransparency = 1
	tagline.Font = Constants.THEME.FONT_BODY
	tagline.TextSize = Constants.THEME.TEXT_SIZE_TAGLINE
	tagline.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
	tagline.TextXAlignment = Enum.TextXAlignment.Left
	tagline.Text = Constants.TAGLINE
	tagline.ZIndex = 12
	tagline.Parent = headerContainer

	-- Left-Stacked Buttons Container (Design A)
	local buttonContainer = Instance.new("Frame")
	buttonContainer.Name = "ButtonContainer"
	buttonContainer.Size = UDim2.new(0, 260, 0, 240)
	buttonContainer.Position = UDim2.new(0, 0, 0.42, 0)
	buttonContainer.BackgroundTransparency = 1
	buttonContainer.ZIndex = 12
	buttonContainer.Parent = contentWrapper

	local buttonLayout = Instance.new("UIListLayout")
	buttonLayout.SortOrder = Enum.SortOrder.LayoutOrder
	buttonLayout.Padding = UDim.new(0, 10)
	buttonLayout.Parent = buttonContainer

	-- 1. START Button (Emphasized with amber accent fill)
	local startBtn = Button.Create({
		Text = "START",
		Type = "Emphasized",
		LayoutOrder = 1,
		OnClick = callbacks.OnStart,
	})
	startBtn.ZIndex = 13
	startBtn.Parent = buttonContainer

	-- 2. OPTIONS Button
	local optionsBtn = Button.Create({
		Text = "OPTIONS",
		Type = "Standard",
		LayoutOrder = 2,
		OnClick = callbacks.OnOptions,
	})
	optionsBtn.ZIndex = 13
	optionsBtn.Parent = buttonContainer

	-- 3. CREDITS Button
	local creditsBtn = Button.Create({
		Text = "CREDITS",
		Type = "Standard",
		LayoutOrder = 3,
		OnClick = callbacks.OnCredits,
	})
	creditsBtn.ZIndex = 13
	creditsBtn.Parent = buttonContainer

	-- 4. EXIT Button
	local exitBtn = Button.Create({
		Text = "EXIT",
		Type = "Standard",
		LayoutOrder = 4,
		OnClick = callbacks.OnExit,
	})
	exitBtn.ZIndex = 13
	exitBtn.Parent = buttonContainer

	-- Bottom Metadata / Version tag
	local footer = Instance.new("TextLabel")
	footer.Name = "Footer"
	footer.Size = UDim2.new(1, 0, 0, 20)
	footer.Position = UDim2.new(0, 0, 1, -20)
	footer.BackgroundTransparency = 1
	footer.Font = Constants.THEME.FONT_BODY
	footer.TextSize = 12
	footer.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
	footer.TextXAlignment = Enum.TextXAlignment.Left
	footer.Text = string.format("BUILD // %s", Constants.VERSION)
	footer.ZIndex = 12
	footer.Parent = contentWrapper

	local selfObj = {} :: MainMenuViewInstance
	selfObj.Frame = frame

	function selfObj:Show()
		frame.Visible = true
		contentWrapper.Visible = true
		contentWrapper.Position = UDim2.new(-0.02, 0, 0, 0)
		Theme.Tween(contentWrapper, { Position = UDim2.new(0, 0, 0, 0) }, Constants.THEME.TRANSITION_DURATION)
		Theme.Tween(leftVignette, { BackgroundTransparency = 0.35 }, Constants.THEME.TRANSITION_DURATION)
	end

	function selfObj:Hide()
		Theme.Tween(leftVignette, { BackgroundTransparency = 1 }, Constants.THEME.TRANSITION_DURATION)
		Theme.Tween(contentWrapper, { Position = UDim2.new(-0.02, 0, 0, 0) }, Constants.THEME.TRANSITION_DURATION).Completed:Connect(function()
			frame.Visible = false
		end)
	end

	function selfObj:Destroy()
		frame:Destroy()
	end

	return selfObj
end

return table.freeze(MainMenuView)
