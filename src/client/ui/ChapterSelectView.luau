--!strict
--[[
	ChapterSelectView.luau
	View controller for the Chapter Selection screen (Phase 3 Step A):
	- Top-left "STORY // SELECT CHAPTER" heading and top-right "< BACK" button
	- Horizontal carousel of chapter cards dynamically generated from ChapterData
	- Unlocked cards display thumbnail and amber accent label
	- Locked cards rendered greyed-out with a "?" icon and no title/description
	- Mouse drag, touch, mouse wheel, and dedicated Left/Right arrow navigation
	- Bottom details panel with chapter title, spoiler-free description, and PLAY button
--]]

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared", 15) or error("[UI] ReplicatedStorage.Shared not found")
local Constants = require(Shared:WaitForChild("Constants"))
local ChapterData = require(Shared:WaitForChild("ChapterData"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local Button = require(script.Parent:WaitForChild("Button"))

local ChapterSelectView = {}
ChapterSelectView.__index = ChapterSelectView

export type ChapterSelectCallbacks = {
	OnBack: () -> (),
	OnPlay: (chapterId: number) -> (),
	IsChapterUnlocked: ((chapterId: number) -> boolean)?,
}

export type ChapterSelectViewInstance = {
	Frame: Frame,
	Show: (self: ChapterSelectViewInstance) -> (),
	Hide: (self: ChapterSelectViewInstance) -> (),
	Destroy: (self: ChapterSelectViewInstance) -> (),
	SelectChapter: (self: ChapterSelectViewInstance, chapterId: number) -> (),
}

function ChapterSelectView.Create(parentGui: ScreenGui, callbacks: ChapterSelectCallbacks): ChapterSelectViewInstance
	local allChapters = ChapterData.GetAllChapters()

	-- Root Container Frame
	local rootFrame = Instance.new("Frame")
	rootFrame.Name = "ChapterSelectFrame"
	rootFrame.Size = UDim2.fromScale(1, 1)
	rootFrame.Position = UDim2.fromScale(0, 0)
	rootFrame.BackgroundTransparency = 1
	rootFrame.Visible = false
	rootFrame.ZIndex = 20
	rootFrame.Parent = parentGui

	-- Dimmed atmospheric backdrop (full-bleed behind top bar)
	local backdrop = Instance.new("Frame")
	backdrop.Name = "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.Position = UDim2.fromScale(0, 0)
	backdrop.BackgroundColor3 = Constants.THEME.COLOR_BACKGROUND_DARK
	backdrop.BackgroundTransparency = 0.4
	backdrop.BorderSizePixel = 0
	backdrop.ZIndex = 20
	backdrop.Parent = rootFrame

	-- Content Safe-Area Wrapper
	local contentWrapper = Instance.new("Frame")
	contentWrapper.Name = "ContentWrapper"
	contentWrapper.Size = UDim2.fromScale(1, 1)
	contentWrapper.Position = UDim2.fromScale(0, 0)
	contentWrapper.BackgroundTransparency = 1
	contentWrapper.ZIndex = 21
	contentWrapper.Parent = rootFrame

	local contentPadding = Instance.new("UIPadding")
	contentPadding.Name = "ContentPadding"
	contentPadding.PaddingTop = UDim.new(0, 48)
	contentPadding.PaddingBottom = UDim.new(0, 20)
	contentPadding.PaddingLeft = UDim.new(0, 48)
	contentPadding.PaddingRight = UDim.new(0, 48)
	contentPadding.Parent = contentWrapper

	-- ─────────────────────────────────────────────────────────────────────────
	-- Top Row: Heading (Left) and Back Button (Right)
	-- ─────────────────────────────────────────────────────────────────────────
	local topRow = Instance.new("Frame")
	topRow.Name = "TopRow"
	topRow.Size = UDim2.new(1, 0, 0, 52)
	topRow.Position = UDim2.new(0, 0, 0, 0)
	topRow.BackgroundTransparency = 1
	topRow.ZIndex = 22
	topRow.Parent = contentWrapper

	local headingContainer = Instance.new("Frame")
	headingContainer.Name = "HeadingContainer"
	headingContainer.Size = UDim2.new(0.7, 0, 1, 0)
	headingContainer.BackgroundTransparency = 1
	headingContainer.ZIndex = 22
	headingContainer.Parent = topRow

	local headingLayout = Instance.new("UIListLayout")
	headingLayout.SortOrder = Enum.SortOrder.LayoutOrder
	headingLayout.Padding = UDim.new(0, 2)
	headingLayout.Parent = headingContainer

	local preheader = Instance.new("TextLabel")
	preheader.Name = "Preheader"
	preheader.LayoutOrder = 1
	preheader.Size = UDim2.new(1, 0, 0, 16)
	preheader.BackgroundTransparency = 1
	preheader.Font = Constants.THEME.FONT_PREHEADER
	preheader.TextSize = 14
	preheader.TextColor3 = Constants.THEME.COLOR_ACCENT
	preheader.TextXAlignment = Enum.TextXAlignment.Left
	preheader.Text = "STORY"
	preheader.ZIndex = 22
	preheader.Parent = headingContainer

	local headingTitle = Instance.new("TextLabel")
	headingTitle.Name = "Title"
	headingTitle.LayoutOrder = 2
	headingTitle.Size = UDim2.new(1, 0, 0, 34)
	headingTitle.BackgroundTransparency = 1
	headingTitle.Font = Constants.THEME.FONT_TITLE
	headingTitle.TextSize = 32
	headingTitle.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	headingTitle.TextXAlignment = Enum.TextXAlignment.Left
	headingTitle.Text = "SELECT CHAPTER"
	headingTitle.ZIndex = 22
	headingTitle.Parent = headingContainer

	local backBtn = Button.Create({
		Text = "< BACK",
		Type = "Secondary",
		Size = UDim2.new(0, 130, 0, 44),
		OnClick = callbacks.OnBack,
	})
	backBtn.AnchorPoint = Vector2.new(1, 0)
	backBtn.Position = UDim2.new(1, 0, 0, 0)
	backBtn.ZIndex = 23
	backBtn.Parent = topRow

	-- ─────────────────────────────────────────────────────────────────────────
	-- Middle Section: Carousel with Left/Right Arrow Navigation
	-- ─────────────────────────────────────────────────────────────────────────
	local carouselArea = Instance.new("Frame")
	carouselArea.Name = "CarouselArea"
	carouselArea.Size = UDim2.new(1, 0, 0, 210)
	carouselArea.Position = UDim2.new(0, 0, 0, 64)
	carouselArea.BackgroundTransparency = 1
	carouselArea.ZIndex = 22
	carouselArea.Parent = contentWrapper

	-- Left Scroll Arrow Button (PC convenience)
	local leftArrow = Instance.new("TextButton")
	leftArrow.Name = "LeftArrow"
	leftArrow.Size = UDim2.new(0, 36, 0, 80)
	leftArrow.Position = UDim2.new(0, -4, 0.45, 0)
	leftArrow.AnchorPoint = Vector2.new(0, 0.5)
	leftArrow.BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG
	leftArrow.BackgroundTransparency = 0.3
	leftArrow.Text = "<"
	leftArrow.Font = Constants.THEME.FONT_TITLE
	leftArrow.TextSize = 28
	leftArrow.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	leftArrow.AutoButtonColor = false
	leftArrow.ZIndex = 25
	leftArrow.Parent = carouselArea
	Theme.CreateCorner(leftArrow, UDim.new(0, 4))
	Theme.CreateStroke(leftArrow, Constants.THEME.COLOR_PANEL_BORDER, 1)

	-- Right Scroll Arrow Button (PC convenience)
	local rightArrow = Instance.new("TextButton")
	rightArrow.Name = "RightArrow"
	rightArrow.Size = UDim2.new(0, 36, 0, 80)
	rightArrow.Position = UDim2.new(1, 4, 0.45, 0)
	rightArrow.AnchorPoint = Vector2.new(1, 0.5)
	rightArrow.BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG
	rightArrow.BackgroundTransparency = 0.3
	rightArrow.Text = ">"
	rightArrow.Font = Constants.THEME.FONT_TITLE
	rightArrow.TextSize = 28
	rightArrow.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	rightArrow.AutoButtonColor = false
	rightArrow.ZIndex = 25
	rightArrow.Parent = carouselArea
	Theme.CreateCorner(rightArrow, UDim.new(0, 4))
	Theme.CreateStroke(rightArrow, Constants.THEME.COLOR_PANEL_BORDER, 1)

	-- Horizontal ScrollingFrame for Chapter Cards
	local scrollingFrame = Instance.new("ScrollingFrame")
	scrollingFrame.Name = "ChapterCarousel"
	scrollingFrame.Size = UDim2.new(1, -76, 1, 0)
	scrollingFrame.Position = UDim2.new(0, 38, 0, 0)
	scrollingFrame.BackgroundTransparency = 1
	scrollingFrame.BorderSizePixel = 0
	scrollingFrame.ScrollingDirection = Enum.ScrollingDirection.X
	scrollingFrame.ScrollBarThickness = 6
	scrollingFrame.ScrollBarImageColor3 = Constants.THEME.COLOR_ACCENT
	scrollingFrame.ScrollBarImageTransparency = 0.2
	scrollingFrame.AutomaticCanvasSize = Enum.AutomaticSize.X
	scrollingFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
	scrollingFrame.ZIndex = 23
	scrollingFrame.Parent = carouselArea

	local cardListLayout = Instance.new("UIListLayout")
	cardListLayout.SortOrder = Enum.SortOrder.LayoutOrder
	cardListLayout.FillDirection = Enum.FillDirection.Horizontal
	cardListLayout.VerticalAlignment = Enum.VerticalAlignment.Top
	cardListLayout.Padding = UDim.new(0, 18)
	cardListLayout.Parent = scrollingFrame

	local cardPadding = Instance.new("UIPadding")
	cardPadding.PaddingTop = UDim.new(0, 4)
	cardPadding.PaddingBottom = UDim.new(0, 10)
	cardPadding.PaddingLeft = UDim.new(0, 6)
	cardPadding.PaddingRight = UDim.new(0, 16)
	cardPadding.Parent = scrollingFrame

	-- ─────────────────────────────────────────────────────────────────────────
	-- Bottom Section: Chapter Details Panel & PLAY Button
	-- ─────────────────────────────────────────────────────────────────────────
	local detailsPanel = Instance.new("Frame")
	detailsPanel.Name = "DetailsPanel"
	detailsPanel.Size = UDim2.new(1, 0, 0, 96)
	detailsPanel.Position = UDim2.new(0, 0, 1, 0)
	detailsPanel.AnchorPoint = Vector2.new(0, 1)
	detailsPanel.BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG
	detailsPanel.BackgroundTransparency = 0.35
	detailsPanel.ZIndex = 22
	detailsPanel.Parent = contentWrapper
	Theme.CreateCorner(detailsPanel, UDim.new(0, 6))
	Theme.CreateStroke(detailsPanel, Constants.THEME.COLOR_PANEL_BORDER, 1)
	Theme.CreatePadding(detailsPanel, 14, 14, 20, 20)

	local detailsInfo = Instance.new("Frame")
	detailsInfo.Name = "DetailsInfo"
	detailsInfo.Size = UDim2.new(1, -180, 1, 0)
	detailsInfo.Position = UDim2.new(0, 0, 0, 0)
	detailsInfo.BackgroundTransparency = 1
	detailsInfo.ZIndex = 23
	detailsInfo.Parent = detailsPanel

	local detailsLayout = Instance.new("UIListLayout")
	detailsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	detailsLayout.Padding = UDim.new(0, 4)
	detailsLayout.Parent = detailsInfo

	local detailsTitle = Instance.new("TextLabel")
	detailsTitle.Name = "DetailsTitle"
	detailsTitle.LayoutOrder = 1
	detailsTitle.Size = UDim2.new(1, 0, 0, 26)
	detailsTitle.BackgroundTransparency = 1
	detailsTitle.Font = Constants.THEME.FONT_TITLE
	detailsTitle.TextSize = 24
	detailsTitle.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	detailsTitle.TextXAlignment = Enum.TextXAlignment.Left
	detailsTitle.Text = ""
	detailsTitle.ZIndex = 23
	detailsTitle.Parent = detailsInfo

	local detailsDesc = Instance.new("TextLabel")
	detailsDesc.Name = "DetailsDesc"
	detailsDesc.LayoutOrder = 2
	detailsDesc.Size = UDim2.new(1, 0, 0, 36)
	detailsDesc.BackgroundTransparency = 1
	detailsDesc.Font = Constants.THEME.FONT_BODY
	detailsDesc.TextSize = 13
	detailsDesc.TextColor3 = Constants.THEME.COLOR_TEXT_SECONDARY
	detailsDesc.TextXAlignment = Enum.TextXAlignment.Left
	detailsDesc.TextWrapped = true
	detailsDesc.Text = ""
	detailsDesc.ZIndex = 23
	detailsDesc.Parent = detailsInfo

	local selectedChapterId: number = 1

	local playBtn = Button.Create({
		Text = "PLAY",
		Type = "Emphasized",
		Size = UDim2.new(0, 160, 0, 48),
		OnClick = function()
			print(string.format("Play chapter: %d", selectedChapterId))
			callbacks.OnPlay(selectedChapterId)
		end,
	})
	playBtn.AnchorPoint = Vector2.new(1, 0.5)
	playBtn.Position = UDim2.new(1, 0, 0.5, 0)
	playBtn.ZIndex = 24
	playBtn.Parent = detailsPanel

	-- ─────────────────────────────────────────────────────────────────────────
	-- Dynamic Card Creation & Selection State
	-- ─────────────────────────────────────────────────────────────────────────
	type CardViewElements = {
		Card: TextButton,
		ThumbnailFrame: Frame,
		Stroke: UIStroke,
		Label: TextLabel,
		Indicator: Frame,
		Chapter: any,
		IsUnlocked: boolean,
	}

	local cardElements: { [number]: CardViewElements } = {}
	local isShaking = false

	local function shakeCard(targetFrame: GuiObject)
		if isShaking then return end
		isShaking = true
		local origPos = targetFrame.Position
		Theme.Tween(targetFrame, { Position = origPos + UDim2.new(0, -6, 0, 0) }, 0.05).Completed:Connect(function()
			Theme.Tween(targetFrame, { Position = origPos + UDim2.new(0, 6, 0, 0) }, 0.05).Completed:Connect(function()
				Theme.Tween(targetFrame, { Position = origPos }, 0.05).Completed:Connect(function()
					isShaking = false
				end)
			end)
		end)
	end

	local function updateDetailsPanel(chapter: any)
		selectedChapterId = chapter.id
		local displayTitle = string.upper(chapter.title)
		if chapter.subtitle and #chapter.subtitle > 0 then
			displayTitle = string.format("%s // %s", displayTitle, string.upper(chapter.subtitle))
		end
		detailsTitle.Text = displayTitle
		detailsDesc.Text = chapter.description or ""
	end

	local function selectChapter(targetId: number)
		local elements = cardElements[targetId]
		if not elements or not elements.IsUnlocked then return end

		for id, el in pairs(cardElements) do
			if id == targetId then
				el.Stroke.Color = Constants.THEME.COLOR_ACCENT
				el.Stroke.Thickness = 2
				el.Label.TextColor3 = Constants.THEME.COLOR_ACCENT
				el.Indicator.BackgroundTransparency = 0
				Theme.Tween(el.ThumbnailFrame, { BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG }, 0.15)
			else
				if el.IsUnlocked then
					el.Stroke.Color = Constants.THEME.COLOR_PANEL_BORDER
					el.Stroke.Thickness = 1
					el.Label.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
					el.Indicator.BackgroundTransparency = 1
				else
					el.Stroke.Color = Constants.THEME.COLOR_PANEL_BORDER
					el.Stroke.Thickness = 1
					el.Label.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
					el.Indicator.BackgroundTransparency = 1
				end
			end
		end

		updateDetailsPanel(elements.Chapter)
	end

	for index, chapter in ipairs(allChapters) do
		local isUnlocked = if callbacks.IsChapterUnlocked
			then callbacks.IsChapterUnlocked(chapter.id)
			else (chapter.unlockedByDefault == true)

		local card = Instance.new("TextButton")
		card.Name = string.format("ChapterCard_%d", chapter.id)
		card.LayoutOrder = index
		card.Size = UDim2.new(0, 240, 0, 180)
		card.BackgroundTransparency = 1
		card.Text = ""
		card.AutoButtonColor = false
		card.ZIndex = 23
		card.Parent = scrollingFrame

		local cardLayout = Instance.new("UIListLayout")
		cardLayout.SortOrder = Enum.SortOrder.LayoutOrder
		cardLayout.Padding = UDim.new(0, 6)
		cardLayout.Parent = card

		-- Thumbnail Area
		local thumbnailFrame = Instance.new("Frame")
		thumbnailFrame.Name = "ThumbnailFrame"
		thumbnailFrame.LayoutOrder = 1
		thumbnailFrame.Size = UDim2.new(1, 0, 0, 140)
		thumbnailFrame.BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG
		thumbnailFrame.BackgroundTransparency = isUnlocked and 0.1 or 0.55
		thumbnailFrame.ClipsDescendants = true
		thumbnailFrame.ZIndex = 24
		thumbnailFrame.Parent = card
		Theme.CreateCorner(thumbnailFrame, UDim.new(0, 4))
		local cardStroke = Theme.CreateStroke(thumbnailFrame, Constants.THEME.COLOR_PANEL_BORDER, 1)

		local label = Instance.new("TextLabel")
		label.Name = "ChapterLabel"
		label.LayoutOrder = 2
		label.Size = UDim2.new(1, 0, 0, 22)
		label.BackgroundTransparency = 1
		label.Font = Constants.THEME.FONT_BUTTON
		label.TextSize = 18
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.ZIndex = 24
		label.Parent = card

		local indicator = Instance.new("Frame")
		indicator.Name = "ActiveIndicator"
		indicator.LayoutOrder = 3
		indicator.Size = UDim2.new(1, 0, 0, 2)
		indicator.BackgroundColor3 = Constants.THEME.COLOR_ACCENT
		indicator.BackgroundTransparency = 1
		indicator.BorderSizePixel = 0
		indicator.ZIndex = 24
		indicator.Parent = card

		if isUnlocked then
			label.Text = string.upper(chapter.title)
			label.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY

			if chapter.thumbnailId and chapter.thumbnailId ~= "rbxassetid://0" and #chapter.thumbnailId > 0 then
				local thumbImg = Instance.new("ImageLabel")
				thumbImg.Name = "ThumbnailImage"
				thumbImg.Size = UDim2.fromScale(1, 1)
				thumbImg.BackgroundTransparency = 1
				thumbImg.ScaleType = Enum.ScaleType.Crop
				thumbImg.Image = chapter.thumbnailId
				thumbImg.ZIndex = 24
				thumbImg.Parent = thumbnailFrame
			else
				-- Atmospheric placeholder graphic matching sketch
				local placeholderBg = Instance.new("Frame")
				placeholderBg.Size = UDim2.fromScale(1, 1)
				placeholderBg.BackgroundColor3 = Color3.fromRGB(22, 32, 29)
				placeholderBg.BackgroundTransparency = 0.2
				placeholderBg.ZIndex = 24
				placeholderBg.Parent = thumbnailFrame

				local stencilTag = Instance.new("TextLabel")
				stencilTag.Size = UDim2.new(1, -20, 0, 24)
				stencilTag.Position = UDim2.new(0, 10, 0.5, -12)
				stencilTag.BackgroundTransparency = 1
				stencilTag.Font = Constants.THEME.FONT_PREHEADER
				stencilTag.TextSize = 12
				stencilTag.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
				stencilTag.Text = "[RECORD ARCHIVE // FIELD SCENE]"
				stencilTag.ZIndex = 24
				stencilTag.Parent = placeholderBg
			end

			card.Activated:Connect(function()
				selectChapter(chapter.id)
			end)
		else
			-- Locked Card: Greyed out, large '?', chapter number only, NO description or title
			label.Text = string.upper(chapter.title)
			label.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED

			local questionMark = Instance.new("TextLabel")
			questionMark.Name = "QuestionMark"
			questionMark.Size = UDim2.fromScale(1, 1)
			questionMark.BackgroundTransparency = 1
			questionMark.Font = Constants.THEME.FONT_TITLE
			questionMark.TextSize = 54
			questionMark.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
			questionMark.TextTransparency = 0.4
			questionMark.Text = "?"
			questionMark.ZIndex = 24
			questionMark.Parent = thumbnailFrame

			card.Activated:Connect(function()
				shakeCard(card)
			end)
		end

		cardElements[chapter.id] = {
			Card = card,
			ThumbnailFrame = thumbnailFrame,
			Stroke = cardStroke,
			Label = label,
			Indicator = indicator,
			Chapter = chapter,
			IsUnlocked = isUnlocked,
		}
	end

	-- Select Chapter 1 by default
	selectChapter(1)

	-- ─────────────────────────────────────────────────────────────────────────
	-- Horizontal Scrolling Helpers (Drag, Touch, PC Arrows, and Mouse Wheel)
	-- ─────────────────────────────────────────────────────────────────────────
	local function scrollCarouselBy(deltaX: number)
		local currentX = scrollingFrame.CanvasPosition.X
		local maxX = math.max(0, scrollingFrame.AbsoluteCanvasSize.X - scrollingFrame.AbsoluteWindowSize.X)
		local targetX = math.clamp(currentX + deltaX, 0, maxX)
		Theme.Tween(scrollingFrame, { CanvasPosition = Vector2.new(targetX, 0) }, 0.22, Enum.EasingStyle.Quad)
	end

	leftArrow.Activated:Connect(function()
		scrollCarouselBy(-258)
	end)

	rightArrow.Activated:Connect(function()
		scrollCarouselBy(258)
	end)

	-- Mouse wheel support: scroll horizontally when mouse is hovering over carousel
	local mouseWheelConn = UserInputService.InputChanged:Connect(function(input: InputObject, gameProcessed: boolean)
		if input.UserInputType == Enum.UserInputType.MouseWheel and rootFrame.Visible then
			local mousePos = UserInputService:GetMouseLocation()
			local pos = scrollingFrame.AbsolutePosition
			local size = scrollingFrame.AbsoluteSize
			if mousePos.X >= pos.X and mousePos.X <= pos.X + size.X and mousePos.Y >= pos.Y and mousePos.Y <= pos.Y + size.Y then
				scrollCarouselBy(-input.Position.Z * 120)
			end
		end
	end)

	-- ─────────────────────────────────────────────────────────────────────────
	-- Responsive Layout Adaptor
	-- ─────────────────────────────────────────────────────────────────────────
	local function updateResponsiveLayout()
		local absSize = rootFrame.AbsoluteSize
		local height = absSize.Y
		local width = absSize.X

		if height <= 0 then return end

		local topInsetVector, _ = GuiService:GetGuiInset()
		local topBarHeight = topInsetVector.Y

		if height < 480 then
			-- Compact Mobile Phone Mode
			local topMargin = 8
			local effectiveTopPadding = topBarHeight + topMargin
			contentPadding.PaddingTop = UDim.new(0, effectiveTopPadding)
			contentPadding.PaddingBottom = UDim.new(0, 10)
			contentPadding.PaddingLeft = UDim.new(0, math.max(math.floor(topInsetVector.X + 16), 24))
			contentPadding.PaddingRight = UDim.new(0, 24)

			headingTitle.TextSize = 24
			headingTitle.Size = UDim2.new(1, 0, 0, 26)
			carouselArea.Position = UDim2.new(0, 0, 0, 44)
			carouselArea.Size = UDim2.new(1, 0, 1, -135)
			detailsPanel.Size = UDim2.new(1, 0, 0, 80)
			detailsTitle.TextSize = 18
			detailsTitle.Size = UDim2.new(1, 0, 0, 20)
			detailsDesc.TextSize = 12
			detailsDesc.Size = UDim2.new(1, 0, 0, 30)
			playBtn.Size = UDim2.new(0, 130, 0, 44)
		elseif height < 760 then
			-- Tablet Mode
			local topMargin = 16
			local effectiveTopPadding = topBarHeight + topMargin
			contentPadding.PaddingTop = UDim.new(0, effectiveTopPadding)
			contentPadding.PaddingBottom = UDim.new(0, 18)
			contentPadding.PaddingLeft = UDim.new(0, 40)
			contentPadding.PaddingRight = UDim.new(0, 40)

			headingTitle.TextSize = 28
			headingTitle.Size = UDim2.new(1, 0, 0, 30)
			carouselArea.Position = UDim2.new(0, 0, 0, 56)
			carouselArea.Size = UDim2.new(1, 0, 1, -170)
			detailsPanel.Size = UDim2.new(1, 0, 0, 92)
			detailsTitle.TextSize = 22
			detailsTitle.Size = UDim2.new(1, 0, 0, 24)
			detailsDesc.TextSize = 13
			detailsDesc.Size = UDim2.new(1, 0, 0, 34)
			playBtn.Size = UDim2.new(0, 150, 0, 46)
		else
			-- Desktop Mode
			local topMargin = 24
			local effectiveTopPadding = topBarHeight + topMargin
			contentPadding.PaddingTop = UDim.new(0, effectiveTopPadding)
			contentPadding.PaddingBottom = UDim.new(0, 24)
			contentPadding.PaddingLeft = UDim.new(0, 56)
			contentPadding.PaddingRight = UDim.new(0, 56)

			headingTitle.TextSize = 32
			headingTitle.Size = UDim2.new(1, 0, 0, 34)
			carouselArea.Position = UDim2.new(0, 0, 0, 64)
			carouselArea.Size = UDim2.new(1, 0, 1, -190)
			detailsPanel.Size = UDim2.new(1, 0, 0, 100)
			detailsTitle.TextSize = 24
			detailsTitle.Size = UDim2.new(1, 0, 0, 26)
			detailsDesc.TextSize = 14
			detailsDesc.Size = UDim2.new(1, 0, 0, 38)
			playBtn.Size = UDim2.new(0, 160, 0, 48)
		end
	end

	local resizeConn = rootFrame:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateResponsiveLayout)
	updateResponsiveLayout()

	-- ─────────────────────────────────────────────────────────────────────────
	-- Instance Interface & Lifecycle
	-- ─────────────────────────────────────────────────────────────────────────
	local selfObj = {} :: ChapterSelectViewInstance
	selfObj.Frame = rootFrame

	function selfObj:Show()
		rootFrame.Visible = true
		contentWrapper.Position = UDim2.new(0.02, 0, 0, 0)
		backdrop.BackgroundTransparency = 1
		Theme.Tween(backdrop, { BackgroundTransparency = 0.35 }, Constants.THEME.TRANSITION_DURATION)
		Theme.Tween(contentWrapper, { Position = UDim2.new(0, 0, 0, 0) }, Constants.THEME.TRANSITION_DURATION)
	end

	function selfObj:Hide()
		Theme.Tween(backdrop, { BackgroundTransparency = 1 }, Constants.THEME.TRANSITION_DURATION)
		Theme.Tween(contentWrapper, { Position = UDim2.new(0.02, 0, 0, 0) }, Constants.THEME.TRANSITION_DURATION).Completed:Connect(function()
			rootFrame.Visible = false
		end)
	end

	function selfObj:SelectChapter(chapterId: number)
		selectChapter(chapterId)
	end

	function selfObj:Destroy()
		if mouseWheelConn then mouseWheelConn:Disconnect() end
		if resizeConn then resizeConn:Disconnect() end
		rootFrame:Destroy()
	end

	return selfObj
end

return table.freeze(ChapterSelectView)

