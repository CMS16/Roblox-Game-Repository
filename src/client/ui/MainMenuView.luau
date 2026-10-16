--!strict
--[[
	MainMenuView.luau
	View controller for the Primary Main Menu Screen matching Design A:
	- Left stacked buttons (Start, Options, Credits, Exit)
	- Header with classification preheader, Title, and Tagline
	- Left-side subtle atmospheric vignette gradient for guaranteed high contrast
	- Zero-risk on-screen positioning and smooth transitions
--]]

local GuiService = game:GetService("GuiService")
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

	local contentPadding = Instance.new("UIPadding")
	contentPadding.Name = "ContentPadding"
	contentPadding.PaddingTop = UDim.new(0, 48)
	contentPadding.PaddingBottom = UDim.new(0, 36)
	contentPadding.PaddingLeft = UDim.new(0, 56)
	contentPadding.PaddingRight = UDim.new(0, 36)
	contentPadding.Parent = contentWrapper

	-- Unified Left Stack (Design A: Header + Spacer + Buttons in strict vertical flow)
	-- Prevents any possible overlap between header and buttons on small screens
	local leftStack = Instance.new("Frame")
	leftStack.Name = "LeftStack"
	leftStack.Size = UDim2.new(0, 280, 1, -28)
	leftStack.Position = UDim2.new(0, 0, 0, 0)
	leftStack.BackgroundTransparency = 1
	leftStack.ZIndex = 12
	leftStack.Parent = contentWrapper

	local stackLayout = Instance.new("UIListLayout")
	stackLayout.SortOrder = Enum.SortOrder.LayoutOrder
	stackLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	stackLayout.VerticalAlignment = Enum.VerticalAlignment.Top
	stackLayout.Padding = UDim.new(0, 24)
	stackLayout.Parent = leftStack

	-- Header Container (LayoutOrder = 1)
	local headerContainer = Instance.new("Frame")
	headerContainer.Name = "HeaderContainer"
	headerContainer.LayoutOrder = 1
	headerContainer.AutomaticSize = Enum.AutomaticSize.Y
	headerContainer.Size = UDim2.new(1, 0, 0, 0)
	headerContainer.BackgroundTransparency = 1
	headerContainer.ZIndex = 12
	headerContainer.Parent = leftStack

	local headerLayout = Instance.new("UIListLayout")
	headerLayout.SortOrder = Enum.SortOrder.LayoutOrder
	headerLayout.Padding = UDim.new(0, 4)
	headerLayout.Parent = headerContainer

	-- 1. Preheader: CLASSIFIED // FIELD FILE (LayoutOrder = 1)
	local preheader = Instance.new("TextLabel")
	preheader.Name = "Preheader"
	preheader.LayoutOrder = 1
	preheader.Size = UDim2.new(1, 0, 0, 18)
	preheader.BackgroundTransparency = 1
	preheader.Font = Constants.THEME.FONT_PREHEADER
	preheader.TextSize = Constants.THEME.TEXT_SIZE_PREHEADER
	preheader.TextColor3 = Constants.THEME.COLOR_ACCENT
	preheader.TextXAlignment = Enum.TextXAlignment.Left
	preheader.Text = Constants.PREHEADER
	preheader.ZIndex = 12
	preheader.Parent = headerContainer

	-- 2. Title: [GAME TITLE] (LayoutOrder = 2)
	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.LayoutOrder = 2
	title.Size = UDim2.new(1, 0, 0, 56)
	title.BackgroundTransparency = 1
	title.Font = Constants.THEME.FONT_TITLE
	title.TextSize = Constants.THEME.TEXT_SIZE_TITLE
	title.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = Constants.GAME_TITLE
	title.ZIndex = 12
	title.Parent = headerContainer

	-- 3. Tagline: [TAGLINE] (LayoutOrder = 3, High contrast, 16px min)
	local tagline = Instance.new("TextLabel")
	tagline.Name = "Tagline"
	tagline.LayoutOrder = 3
	tagline.Size = UDim2.new(1, 0, 0, 22)
	tagline.BackgroundTransparency = 1
	tagline.Font = Constants.THEME.FONT_BODY
	tagline.TextSize = Constants.THEME.TEXT_SIZE_TAGLINE
	tagline.TextColor3 = Constants.THEME.COLOR_TEXT_SECONDARY -- High-contrast crisp silver-white
	tagline.TextXAlignment = Enum.TextXAlignment.Left
	tagline.Text = Constants.TAGLINE
	tagline.ZIndex = 12
	tagline.Parent = headerContainer

	-- Left-Stacked Buttons Container (LayoutOrder = 2 inside LeftStack)
	local buttonContainer = Instance.new("Frame")
	buttonContainer.Name = "ButtonContainer"
	buttonContainer.LayoutOrder = 2
	buttonContainer.AutomaticSize = Enum.AutomaticSize.Y
	buttonContainer.Size = UDim2.new(1, 0, 0, 0)
	buttonContainer.BackgroundTransparency = 1
	buttonContainer.ZIndex = 12
	buttonContainer.Parent = leftStack

	local buttonLayout = Instance.new("UIListLayout")
	buttonLayout.SortOrder = Enum.SortOrder.LayoutOrder
	buttonLayout.Padding = UDim.new(0, 8)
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

	-- Bottom Metadata / Version tag (Anchored to bottom-left with safe padding)
	local footer = Instance.new("TextLabel")
	footer.Name = "Footer"
	footer.Size = UDim2.new(1, 0, 0, 20)
	footer.Position = UDim2.new(0, 0, 1, 0)
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.BackgroundTransparency = 1
	footer.Font = Constants.THEME.FONT_BODY
	footer.TextSize = 14 -- Readable build text
	footer.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED -- Crisp high-contrast slate-silver
	footer.TextXAlignment = Enum.TextXAlignment.Left
	footer.Text = string.format("BUILD // %s", Constants.VERSION)
	footer.ZIndex = 12
	footer.Parent = contentWrapper

	-- ─────────────────────────────────────────────────────────────────────────
	-- Responsive Layout Adaptor: Phone, Tablet, and Desktop
	-- ─────────────────────────────────────────────────────────────────────────
	local function updateResponsiveLayout()
		local absSize = frame.AbsoluteSize
		local height = absSize.Y
		local width = absSize.X

		if height <= 0 then return end

		-- Query real top safe-area inset (Roblox top bar / dynamic island / notch)
		local topInsetVector, _ = GuiService:GetGuiInset()
		local topBarHeight = topInsetVector.Y

		if height < 480 then
			-- Compact Mobile Phone Mode (e.g. 360p, 375p iPhone SE, 390p iPhone 12/14/16)
			local phoneTopMargin = 8
			local effectiveTopPadding = topBarHeight + phoneTopMargin
			contentPadding.PaddingTop = UDim.new(0, effectiveTopPadding)
			contentPadding.PaddingBottom = UDim.new(0, 10)
			contentPadding.PaddingLeft = UDim.new(0, math.max(math.floor(topInsetVector.X + 16), math.clamp(math.floor(width * 0.05), 24, 48)))
			contentPadding.PaddingRight = UDim.new(0, 20)

			title.TextSize = 36
			title.Size = UDim2.new(1, 0, 0, 38)
			tagline.TextSize = 16
			preheader.TextSize = 14
			stackLayout.Padding = UDim.new(0, 6)
			buttonLayout.Padding = UDim.new(0, 4)
			leftStack.Size = UDim2.new(0, math.clamp(math.floor(width * 0.42), 240, 300), 1, -22)
			footer.TextSize = 13

			print(string.format("[MainMenuView] Layout: Phone (%dx%d) | TopInset=%dpx + Margin=%dpx -> PaddingTop=%dpx",
				width, height, topBarHeight, phoneTopMargin, effectiveTopPadding))
		elseif height < 760 then
			-- Tablet / Medium Viewport Mode (e.g. iPad, small window)
			local tabletTopMargin = 16
			local effectiveTopPadding = topBarHeight + tabletTopMargin
			contentPadding.PaddingTop = UDim.new(0, effectiveTopPadding)
			contentPadding.PaddingBottom = UDim.new(0, 24)
			contentPadding.PaddingLeft = UDim.new(0, 48)
			contentPadding.PaddingRight = UDim.new(0, 32)

			title.TextSize = 48
			title.Size = UDim2.new(1, 0, 0, 52)
			tagline.TextSize = 16
			preheader.TextSize = 15
			stackLayout.Padding = UDim.new(0, 16)
			buttonLayout.Padding = UDim.new(0, 8)
			leftStack.Size = UDim2.new(0, 280, 1, -28)
			footer.TextSize = 14

			print(string.format("[MainMenuView] Layout: Tablet (%dx%d) | TopInset=%dpx + Margin=%dpx -> PaddingTop=%dpx",
				width, height, topBarHeight, tabletTopMargin, effectiveTopPadding))
		else
			-- Desktop / Large Display Mode (1080p, 1440p)
			local desktopTopMargin = 28
			local effectiveTopPadding = topBarHeight + desktopTopMargin
			contentPadding.PaddingTop = UDim.new(0, effectiveTopPadding)
			contentPadding.PaddingBottom = UDim.new(0, 36)
			contentPadding.PaddingLeft = UDim.new(0, 56)
			contentPadding.PaddingRight = UDim.new(0, 36)

			title.TextSize = Constants.THEME.TEXT_SIZE_TITLE -- 54
			title.Size = UDim2.new(1, 0, 0, 56)
			tagline.TextSize = Constants.THEME.TEXT_SIZE_TAGLINE -- 16
			preheader.TextSize = Constants.THEME.TEXT_SIZE_PREHEADER -- 15
			stackLayout.Padding = UDim.new(0, 24)
			buttonLayout.Padding = UDim.new(0, 10)
			leftStack.Size = UDim2.new(0, 290, 1, -36)
			footer.TextSize = 14

			print(string.format("[MainMenuView] Layout: Desktop (%dx%d) | TopInset=%dpx + Margin=%dpx -> PaddingTop=%dpx",
				width, height, topBarHeight, desktopTopMargin, effectiveTopPadding))
		end
	end

	local resizeConn = frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateResponsiveLayout)
	updateResponsiveLayout()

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
		if resizeConn then
			resizeConn:Disconnect()
		end
		frame:Destroy()
	end

	return selfObj
end

return table.freeze(MainMenuView)
