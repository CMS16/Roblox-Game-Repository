--!strict
--[[
	ChapterSelectView.luau
	View controller for the Chapter Selection screen (Phase 3 Step A Polish):
	- Top-left "STORY // SELECT CHAPTER" heading and top-right "< BACK" button
	- Horizontal carousel of chapter cards dynamically generated from ChapterData
	- Left padding so first card is never clipped; CanvasPosition resets on open
	- Selected card automatically scrolled into view
	- Left/Right navigation arrows disabled and dimmed at start/end of carousel
	- Subtle hover and press tactile feedback for cards, PLAY button, and arrows
	- Single-connection debounced PLAY button with immediate action feedback
	- High-contrast, scalable details panel description (tested for phone viewport)
	- Build version label reading Constants.VERSION
--]]

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared", 15) or error("[UI] ReplicatedStorage.Shared not found")
local Constants = require(Shared:WaitForChild("Constants"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local ChapterData = require(Shared:WaitForChild("ChapterData"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local Button = require(script.Parent:WaitForChild("Button"))

--[[
	Queries the GetProgress RemoteFunction on the server to retrieve unlocked chapters.
	- Chapter 1 must ALWAYS be unlocked.
	- If the call fails or takes more than 3 seconds, falls back to Chapter 1 only without erroring.
--]]
local function fetchUnlockedChapters(): { [number]: boolean }
	local unlockedMap: { [number]: boolean } = { [1] = true }

	local ok, remote = pcall(function()
		return Remotes.GetRemoteFunction(Constants.REMOTES.GET_PROGRESS)
	end)

	if not ok or not remote then
		return unlockedMap
	end

	local completed = false
	local progressData: any = nil

	task.spawn(function()
		local invokeOk, res = pcall(function()
			return remote:InvokeServer()
		end)
		if invokeOk and typeof(res) == "table" then
			progressData = res
		end
		completed = true
	end)

	local elapsed = 0
	while not completed and elapsed < 3.0 do
		elapsed += task.wait(0.05)
	end

	if progressData and typeof(progressData.unlockedChapters) == "table" then
		for _, chapterId in ipairs(progressData.unlockedChapters) do
			if typeof(chapterId) == "number" then
				unlockedMap[chapterId] = true
			end
		end
	end

	unlockedMap[1] = true -- Rule: Chapter 1 is always unlocked
	return unlockedMap
end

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
	PrepareForShow: (self: ChapterSelectViewInstance) -> (),
	ResetPlayButton: (self: ChapterSelectViewInstance) -> (),
	Destroy: (self: ChapterSelectViewInstance) -> (),
	SelectChapter: (self: ChapterSelectViewInstance, chapterId: number) -> (),
	RefreshUnlockedChapters: ((self: ChapterSelectViewInstance) -> ())?,
}

function ChapterSelectView.Create(parentGui: ScreenGui, callbacks: ChapterSelectCallbacks): ChapterSelectViewInstance
	local allChapters = ChapterData.GetAllChapters()

	-- Root Container Frame (Full screen plain frame to preserve razor-sharp text and assets)
	local rootFrame = Instance.new("Frame")
	rootFrame.Name = "ChapterSelectFrame"
	rootFrame.Size = UDim2.fromScale(1, 1)
	rootFrame.Position = UDim2.fromScale(0, 0)
	rootFrame.BackgroundTransparency = 1
	rootFrame.BorderSizePixel = 0
	rootFrame.Visible = false
	rootFrame.ZIndex = 20
	rootFrame.Parent = parentGui

	-- Dimmed atmospheric backdrop (full-bleed behind top bar)
	local backdrop = Instance.new("Frame")
	backdrop.Name = "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.Position = UDim2.fromScale(0, 0)
	backdrop.BackgroundColor3 = Constants.THEME.COLOR_BACKGROUND_DARK
	backdrop.BackgroundTransparency = 0.35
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
	contentPadding.PaddingBottom = UDim.new(0, 14)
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
	local leftArrowStroke = Theme.CreateStroke(leftArrow, Constants.THEME.COLOR_PANEL_BORDER, 1)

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
	local rightArrowStroke = Theme.CreateStroke(rightArrow, Constants.THEME.COLOR_PANEL_BORDER, 1)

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

	-- Left and right padding inside carousel so the first and last cards are never clipped
	local cardPadding = Instance.new("UIPadding")
	cardPadding.Name = "CardPadding"
	cardPadding.PaddingTop = UDim.new(0, 4)
	cardPadding.PaddingBottom = UDim.new(0, 10)
	cardPadding.PaddingLeft = UDim.new(0, 24)
	cardPadding.PaddingRight = UDim.new(0, 24)
	cardPadding.Parent = scrollingFrame

	-- ─────────────────────────────────────────────────────────────────────────
	-- Bottom Section: Chapter Details Panel, PLAY Button & Build Version Tag
	-- ─────────────────────────────────────────────────────────────────────────
	local detailsPanel = Instance.new("Frame")
	detailsPanel.Name = "DetailsPanel"
	detailsPanel.Size = UDim2.new(1, 0, 0, 96)
	detailsPanel.Position = UDim2.new(0, 0, 1, -18)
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
	detailsTitle.TextSize = 26
	detailsTitle.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	detailsTitle.TextXAlignment = Enum.TextXAlignment.Left
	detailsTitle.Text = ""
	detailsTitle.ZIndex = 23
	detailsTitle.Parent = detailsInfo

	local detailsDesc = Instance.new("TextLabel")
	detailsDesc.Name = "DetailsDesc"
	detailsDesc.LayoutOrder = 2
	detailsDesc.Size = UDim2.new(1, 0, 0, 40)
	detailsDesc.BackgroundTransparency = 1
	detailsDesc.Font = Constants.THEME.FONT_BODY
	detailsDesc.TextSize = 16 -- Increased text size for clear readability
	detailsDesc.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY -- Pure off-white for maximum contrast
	detailsDesc.TextXAlignment = Enum.TextXAlignment.Left
	detailsDesc.TextWrapped = true
	detailsDesc.Text = ""
	detailsDesc.ZIndex = 23
	detailsDesc.Parent = detailsInfo

	-- Build label reading Constants.VERSION
	local buildLabel = Instance.new("TextLabel")
	buildLabel.Name = "BuildLabel"
	buildLabel.Size = UDim2.new(0, 200, 0, 14)
	buildLabel.Position = UDim2.new(0, 4, 1, 0)
	buildLabel.AnchorPoint = Vector2.new(0, 1)
	buildLabel.BackgroundTransparency = 1
	buildLabel.Font = Constants.THEME.FONT_BODY
	buildLabel.TextSize = 12
	buildLabel.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
	buildLabel.TextXAlignment = Enum.TextXAlignment.Left
	buildLabel.Text = string.format("BUILD // %s", Constants.VERSION)
	buildLabel.ZIndex = 22
	buildLabel.Parent = contentWrapper

	local selectedChapterId: number = 1
	local isPlayDebounced = false

	-- Standalone PLAY button with robust debounce, single Activated connection, and tactile feedback
	local playBtn = Instance.new("TextButton")
	playBtn.Name = "PlayButton"
	playBtn.Size = UDim2.new(0, 160, 0, 48)
	playBtn.AnchorPoint = Vector2.new(1, 0.5)
	playBtn.Position = UDim2.new(1, 0, 0.5, 0)
	playBtn.BackgroundColor3 = Constants.THEME.COLOR_BUTTON_START_BG
	playBtn.AutoButtonColor = false
	playBtn.Text = ""
	playBtn.ZIndex = 24
	playBtn.Parent = detailsPanel
	Theme.CreateCorner(playBtn, UDim.new(0, 4))

	local playBtnLabel = Instance.new("TextLabel")
	playBtnLabel.Name = "ButtonLabel"
	playBtnLabel.Size = UDim2.fromScale(1, 1)
	playBtnLabel.BackgroundTransparency = 1
	playBtnLabel.Font = Constants.THEME.FONT_BUTTON
	playBtnLabel.TextSize = 25
	playBtnLabel.TextColor3 = Constants.THEME.COLOR_BUTTON_START_TEXT
	playBtnLabel.Text = "PLAY"
	playBtnLabel.TextXAlignment = Enum.TextXAlignment.Center
	playBtnLabel.ZIndex = 25
	playBtnLabel.Parent = playBtn

	-- Subtle PLAY button hover & press feedback
	playBtn.MouseEnter:Connect(function()
		if not isPlayDebounced then
			Theme.Tween(playBtn, { BackgroundColor3 = Constants.THEME.COLOR_BUTTON_START_HOVER_BG }, 0.15)
		end
	end)

	playBtn.MouseLeave:Connect(function()
		if not isPlayDebounced then
			Theme.Tween(playBtn, { BackgroundColor3 = Constants.THEME.COLOR_BUTTON_START_BG }, 0.15)
		end
	end)

	playBtn.MouseButton1Down:Connect(function()
		if not isPlayDebounced then
			Theme.Tween(playBtn, { Position = UDim2.new(1, 0, 0.5, 2) }, 0.05)
		end
	end)

	playBtn.MouseButton1Up:Connect(function()
		Theme.Tween(playBtn, { Position = UDim2.new(1, 0, 0.5, 0) }, 0.08)
	end)

	-- Single connected Activated handler with strict debounce flag
	playBtn.Activated:Connect(function()
		if isPlayDebounced then
			return
		end
		isPlayDebounced = true

		-- Immediate tactile action feedback: indicate launch state
		playBtnLabel.Text = "LAUNCHING..."
		Theme.Tween(playBtn, { BackgroundColor3 = Constants.THEME.COLOR_ACCENT_DARK }, 0.1)

		print(string.format("Play chapter: %d", selectedChapterId))
		callbacks.OnPlay(selectedChapterId)
	end)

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
		Index: number,
		UnlockedContainer: Frame,
		QuestionMark: TextLabel,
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

	-- Scrolls carousel so the target card is fully within view
	local function scrollToCard(chapterId: number, instant: boolean?)
		local el = cardElements[chapterId]
		if not el then return end

		local cardIndex = el.Index
		local cardWidth = 240
		local cardSpacing = 18
		local padLeft = cardPadding.PaddingLeft.Offset
		local cardStartX = padLeft + (cardIndex - 1) * (cardWidth + cardSpacing)
		local cardEndX = cardStartX + cardWidth

		local currentScroll = scrollingFrame.CanvasPosition.X
		local windowWidth = scrollingFrame.AbsoluteWindowSize.X
		local targetScroll = currentScroll

		if cardStartX < currentScroll + padLeft then
			targetScroll = math.max(0, cardStartX - padLeft)
		elseif cardEndX > currentScroll + windowWidth - padLeft then
			targetScroll = math.max(0, cardEndX - windowWidth + padLeft)
		end

		local maxX = math.max(0, scrollingFrame.AbsoluteCanvasSize.X - scrollingFrame.AbsoluteWindowSize.X)
		targetScroll = math.clamp(targetScroll, 0, maxX)

		if instant then
			scrollingFrame.CanvasPosition = Vector2.new(targetScroll, 0)
		else
			Theme.Tween(scrollingFrame, { CanvasPosition = Vector2.new(targetScroll, 0) }, 0.25, Enum.EasingStyle.Quad)
		end
	end

	local function selectChapter(targetId: number, skipScroll: boolean?)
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

		if not skipScroll then
			scrollToCard(targetId)
		end
	end

	--[[
		Updates an individual card's unlocked visual presentation without re-creating GUI instances.
		- If unlocked: shows thumbnail/placeholder graphic, enables primary text, active selection styling.
		- If locked: shows large '?' symbol, muted text, and card shake feedback on click.
	--]]
	local function setCardUnlockedState(chapterId: number, isUnlocked: boolean)
		local el = cardElements[chapterId]
		if not el then return end

		el.IsUnlocked = isUnlocked
		el.ThumbnailFrame.BackgroundTransparency = isUnlocked and 0.1 or 0.55
		el.UnlockedContainer.Visible = isUnlocked
		el.QuestionMark.Visible = not isUnlocked

		if isUnlocked then
			if selectedChapterId == chapterId then
				el.Stroke.Color = Constants.THEME.COLOR_ACCENT
				el.Stroke.Thickness = 2
				el.Label.TextColor3 = Constants.THEME.COLOR_ACCENT
				el.Indicator.BackgroundTransparency = 0
			else
				el.Stroke.Color = Constants.THEME.COLOR_PANEL_BORDER
				el.Stroke.Thickness = 1
				el.Label.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
				el.Indicator.BackgroundTransparency = 1
			end
		else
			el.Stroke.Color = Constants.THEME.COLOR_PANEL_BORDER
			el.Stroke.Thickness = 1
			el.Label.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
			el.Indicator.BackgroundTransparency = 1
		end
	end

	--[[
		Queries unlocked chapters from GetProgress RemoteFunction and updates all carousel cards.
		Guarantees Chapter 1 is always unlocked.
	--]]
	local function refreshUnlockedCards()
		local unlockedMap = fetchUnlockedChapters()
		for _, chapter in ipairs(allChapters) do
			local isUnlocked = (chapter.id == 1) or (unlockedMap[chapter.id] == true)
			if callbacks.IsChapterUnlocked then
				isUnlocked = isUnlocked or callbacks.IsChapterUnlocked(chapter.id)
			end
			setCardUnlockedState(chapter.id, isUnlocked)
		end
		-- Keep selection on a valid unlocked card
		local current = cardElements[selectedChapterId]
		if not current or not current.IsUnlocked then
			selectChapter(1, true)
		end
	end

	for index, chapter in ipairs(allChapters) do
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
		thumbnailFrame.Position = UDim2.new(0, 0, 0, 0)
		thumbnailFrame.BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG
		thumbnailFrame.BackgroundTransparency = 0.55
		thumbnailFrame.ClipsDescendants = true
		thumbnailFrame.ZIndex = 24
		thumbnailFrame.Parent = card
		Theme.CreateCorner(thumbnailFrame, UDim.new(0, 4))
		local cardStroke = Theme.CreateStroke(thumbnailFrame, Constants.THEME.COLOR_PANEL_BORDER, 1)

		-- Unlocked graphic container
		local unlockedContainer = Instance.new("Frame")
		unlockedContainer.Name = "UnlockedContainer"
		unlockedContainer.Size = UDim2.fromScale(1, 1)
		unlockedContainer.BackgroundTransparency = 1
		unlockedContainer.ZIndex = 24
		unlockedContainer.Visible = false
		unlockedContainer.Parent = thumbnailFrame

		if chapter.thumbnailId and chapter.thumbnailId ~= "rbxassetid://0" and #chapter.thumbnailId > 0 then
			local thumbImg = Instance.new("ImageLabel")
			thumbImg.Name = "ThumbnailImage"
			thumbImg.Size = UDim2.fromScale(1, 1)
			thumbImg.BackgroundTransparency = 1
			thumbImg.ScaleType = Enum.ScaleType.Crop
			thumbImg.Image = chapter.thumbnailId
			thumbImg.ZIndex = 24
			thumbImg.Parent = unlockedContainer
		else
			-- Atmospheric placeholder graphic matching sketch
			local placeholderBg = Instance.new("Frame")
			placeholderBg.Name = "PlaceholderBg"
			placeholderBg.Size = UDim2.fromScale(1, 1)
			placeholderBg.BackgroundColor3 = Color3.fromRGB(22, 32, 29)
			placeholderBg.BackgroundTransparency = 0.2
			placeholderBg.ZIndex = 24
			placeholderBg.Parent = unlockedContainer

			local stencilTag = Instance.new("TextLabel")
			stencilTag.Name = "StencilTag"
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

		-- Locked visual container (Question Mark)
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
		questionMark.Visible = true
		questionMark.Parent = thumbnailFrame

		local label = Instance.new("TextLabel")
		label.Name = "ChapterLabel"
		label.LayoutOrder = 2
		label.Size = UDim2.new(1, 0, 0, 22)
		label.BackgroundTransparency = 1
		label.Font = Constants.THEME.FONT_BUTTON
		label.TextSize = 18
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.Text = string.upper(chapter.title)
		label.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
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

		-- Subtle hover feedback for unlocked cards
		card.MouseEnter:Connect(function()
			local el = cardElements[chapter.id]
			if not el or not el.IsUnlocked then return end
			if selectedChapterId ~= chapter.id then
				Theme.Tween(cardStroke, { Color = Constants.THEME.COLOR_PANEL_BORDER }, 0.15)
				Theme.Tween(thumbnailFrame, { BackgroundColor3 = Color3.fromRGB(24, 34, 30) }, 0.15)
				Theme.Tween(label, { TextColor3 = Constants.THEME.COLOR_BUTTON_HOVER_TEXT }, 0.15)
			else
				Theme.Tween(cardStroke, { Color = Constants.THEME.COLOR_ACCENT_HOVER }, 0.15)
				Theme.Tween(label, { TextColor3 = Constants.THEME.COLOR_ACCENT_HOVER }, 0.15)
			end
		end)

		card.MouseLeave:Connect(function()
			local el = cardElements[chapter.id]
			if not el or not el.IsUnlocked then return end
			if selectedChapterId ~= chapter.id then
				Theme.Tween(cardStroke, { Color = Constants.THEME.COLOR_PANEL_BORDER }, 0.15)
				Theme.Tween(thumbnailFrame, { BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG }, 0.15)
				Theme.Tween(label, { TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY }, 0.15)
			else
				Theme.Tween(cardStroke, { Color = Constants.THEME.COLOR_ACCENT }, 0.15)
				Theme.Tween(label, { TextColor3 = Constants.THEME.COLOR_ACCENT }, 0.15)
			end
		end)

		-- Subtle press feedback (2px tactile dip for unlocked cards)
		card.MouseButton1Down:Connect(function()
			local el = cardElements[chapter.id]
			if el and el.IsUnlocked then
				Theme.Tween(thumbnailFrame, { Position = UDim2.new(0, 0, 0, 2) }, 0.05)
			end
		end)

		card.MouseButton1Up:Connect(function()
			local el = cardElements[chapter.id]
			if el and el.IsUnlocked then
				Theme.Tween(thumbnailFrame, { Position = UDim2.new(0, 0, 0, 0) }, 0.08)
			end
		end)

		-- Click activation: unlocked selects chapter, locked plays subtle rejection shake
		card.Activated:Connect(function()
			local el = cardElements[chapter.id]
			if el and el.IsUnlocked then
				selectChapter(chapter.id)
			else
				shakeCard(card)
			end
		end)

		cardElements[chapter.id] = {
			Card = card,
			ThumbnailFrame = thumbnailFrame,
			Stroke = cardStroke,
			Label = label,
			Indicator = indicator,
			Chapter = chapter,
			IsUnlocked = (chapter.id == 1),
			Index = index,
			UnlockedContainer = unlockedContainer,
			QuestionMark = questionMark,
		}
	end

	-- Initialize cards: Chapter 1 is always unlocked by default
	for _, chapter in ipairs(allChapters) do
		local isUnlocked = (chapter.id == 1)
		if callbacks.IsChapterUnlocked then
			isUnlocked = isUnlocked or callbacks.IsChapterUnlocked(chapter.id)
		end
		setCardUnlockedState(chapter.id, isUnlocked)
	end

	-- Fetch progress from server in background to unlock saved player progress
	task.spawn(function()
		refreshUnlockedCards()
	end)

	-- ─────────────────────────────────────────────────────────────────────────
	-- Horizontal Scrolling Helpers & Dynamic Arrow Dimming
	-- ─────────────────────────────────────────────────────────────────────────
	local function updateArrowStates()
		local currentX = scrollingFrame.CanvasPosition.X
		local maxX = math.max(0, scrollingFrame.AbsoluteCanvasSize.X - scrollingFrame.AbsoluteWindowSize.X)

		local isAtStart = currentX <= 4
		local isAtEnd = currentX >= (maxX - 4) or maxX <= 0

		-- Update Left Arrow
		leftArrow.Active = not isAtStart
		leftArrow.AutoButtonColor = not isAtStart
		Theme.Tween(leftArrow, {
			BackgroundTransparency = isAtStart and 0.85 or 0.3,
			TextTransparency = isAtStart and 0.7 or 0,
		}, 0.15)
		Theme.Tween(leftArrowStroke, {
			Transparency = isAtStart and 0.85 or 0,
		}, 0.15)

		-- Update Right Arrow
		rightArrow.Active = not isAtEnd
		rightArrow.AutoButtonColor = not isAtEnd
		Theme.Tween(rightArrow, {
			BackgroundTransparency = isAtEnd and 0.85 or 0.3,
			TextTransparency = isAtEnd and 0.7 or 0,
		}, 0.15)
		Theme.Tween(rightArrowStroke, {
			Transparency = isAtEnd and 0.85 or 0,
		}, 0.15)
	end

	local function scrollCarouselBy(deltaX: number)
		local currentX = scrollingFrame.CanvasPosition.X
		local maxX = math.max(0, scrollingFrame.AbsoluteCanvasSize.X - scrollingFrame.AbsoluteWindowSize.X)
		local targetX = math.clamp(currentX + deltaX, 0, maxX)
		local t = Theme.Tween(scrollingFrame, { CanvasPosition = Vector2.new(targetX, 0) }, 0.22, Enum.EasingStyle.Quad)
		t.Completed:Connect(updateArrowStates)
	end

	leftArrow.Activated:Connect(function()
		if leftArrow.Active then
			scrollCarouselBy(-258)
		end
	end)

	rightArrow.Activated:Connect(function()
		if rightArrow.Active then
			scrollCarouselBy(258)
		end
	end)

	-- Subtle hover & press feedback on navigation arrows
	leftArrow.MouseEnter:Connect(function()
		if leftArrow.Active then
			Theme.Tween(leftArrow, { BackgroundColor3 = Constants.THEME.COLOR_PANEL_BORDER }, 0.15)
			Theme.Tween(leftArrow, { TextColor3 = Constants.THEME.COLOR_ACCENT }, 0.15)
			Theme.Tween(leftArrowStroke, { Color = Constants.THEME.COLOR_ACCENT }, 0.15)
		end
	end)
	leftArrow.MouseLeave:Connect(function()
		if leftArrow.Active then
			Theme.Tween(leftArrow, { BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG }, 0.15)
			Theme.Tween(leftArrow, { TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY }, 0.15)
			Theme.Tween(leftArrowStroke, { Color = Constants.THEME.COLOR_PANEL_BORDER }, 0.15)
		end
	end)
	leftArrow.MouseButton1Down:Connect(function()
		if leftArrow.Active then
			Theme.Tween(leftArrow, { Position = UDim2.new(0, -6, 0.45, 0) }, 0.05)
		end
	end)
	leftArrow.MouseButton1Up:Connect(function()
		Theme.Tween(leftArrow, { Position = UDim2.new(0, -4, 0.45, 0) }, 0.08)
	end)

	rightArrow.MouseEnter:Connect(function()
		if rightArrow.Active then
			Theme.Tween(rightArrow, { BackgroundColor3 = Constants.THEME.COLOR_PANEL_BORDER }, 0.15)
			Theme.Tween(rightArrow, { TextColor3 = Constants.THEME.COLOR_ACCENT }, 0.15)
			Theme.Tween(rightArrowStroke, { Color = Constants.THEME.COLOR_ACCENT }, 0.15)
		end
	end)
	rightArrow.MouseLeave:Connect(function()
		if rightArrow.Active then
			Theme.Tween(rightArrow, { BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG }, 0.15)
			Theme.Tween(rightArrow, { TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY }, 0.15)
			Theme.Tween(rightArrowStroke, { Color = Constants.THEME.COLOR_PANEL_BORDER }, 0.15)
		end
	end)
	rightArrow.MouseButton1Down:Connect(function()
		if rightArrow.Active then
			Theme.Tween(rightArrow, { Position = UDim2.new(1, 6, 0.45, 0) }, 0.05)
		end
	end)
	rightArrow.MouseButton1Up:Connect(function()
		Theme.Tween(rightArrow, { Position = UDim2.new(1, 4, 0.45, 0) }, 0.08)
	end)

	-- Update arrows on canvas changes
	local canvasPosConn = scrollingFrame:GetPropertyChangedSignal("CanvasPosition"):Connect(updateArrowStates)
	local canvasSizeConn = scrollingFrame:GetPropertyChangedSignal("AbsoluteCanvasSize"):Connect(updateArrowStates)
	local windowSizeConn = scrollingFrame:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(updateArrowStates)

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
	-- Responsive Layout Adaptor: Phone, Tablet, and Desktop
	-- ─────────────────────────────────────────────────────────────────────────
	local function updateResponsiveLayout()
		local absSize = rootFrame.AbsoluteSize
		local height = absSize.Y
		local width = absSize.X

		if height <= 0 then return end

		local topInsetVector, _ = GuiService:GetGuiInset()
		local topBarHeight = topInsetVector.Y

		if height < 480 then
			-- Compact Mobile Phone Mode (e.g. iPhone SE, iPhone 12/14/16 landscape)
			local topMargin = 8
			local effectiveTopPadding = topBarHeight + topMargin
			contentPadding.PaddingTop = UDim.new(0, effectiveTopPadding)
			contentPadding.PaddingBottom = UDim.new(0, 8)
			contentPadding.PaddingLeft = UDim.new(0, math.max(math.floor(topInsetVector.X + 16), 24))
			contentPadding.PaddingRight = UDim.new(0, 24)

			headingTitle.TextSize = 24
			headingTitle.Size = UDim2.new(1, 0, 0, 26)
			carouselArea.Position = UDim2.new(0, 0, 0, 44)
			carouselArea.Size = UDim2.new(1, 0, 1, -145)
			detailsPanel.Size = UDim2.new(1, 0, 0, 84)
			detailsInfo.Size = UDim2.new(1, -150, 1, 0)
			detailsTitle.TextSize = 20
			detailsTitle.Size = UDim2.new(1, 0, 0, 22)
			detailsDesc.TextSize = 14 -- Crisp and readable on phone screen
			detailsDesc.Size = UDim2.new(1, 0, 0, 36)
			playBtn.Size = UDim2.new(0, 130, 0, 44)
			playBtnLabel.TextSize = 22
		elseif height < 760 then
			-- Tablet Mode
			local topMargin = 16
			local effectiveTopPadding = topBarHeight + topMargin
			contentPadding.PaddingTop = UDim.new(0, effectiveTopPadding)
			contentPadding.PaddingBottom = UDim.new(0, 14)
			contentPadding.PaddingLeft = UDim.new(0, 40)
			contentPadding.PaddingRight = UDim.new(0, 40)

			headingTitle.TextSize = 28
			headingTitle.Size = UDim2.new(1, 0, 0, 30)
			carouselArea.Position = UDim2.new(0, 0, 0, 56)
			carouselArea.Size = UDim2.new(1, 0, 1, -170)
			detailsPanel.Size = UDim2.new(1, 0, 0, 92)
			detailsInfo.Size = UDim2.new(1, -170, 1, 0)
			detailsTitle.TextSize = 22
			detailsTitle.Size = UDim2.new(1, 0, 0, 24)
			detailsDesc.TextSize = 15
			detailsDesc.Size = UDim2.new(1, 0, 0, 36)
			playBtn.Size = UDim2.new(0, 150, 0, 46)
			playBtnLabel.TextSize = 24
		else
			-- Desktop Mode
			local topMargin = 24
			local effectiveTopPadding = topBarHeight + topMargin
			contentPadding.PaddingTop = UDim.new(0, effectiveTopPadding)
			contentPadding.PaddingBottom = UDim.new(0, 20)
			contentPadding.PaddingLeft = UDim.new(0, 56)
			contentPadding.PaddingRight = UDim.new(0, 56)

			headingTitle.TextSize = 32
			headingTitle.Size = UDim2.new(1, 0, 0, 34)
			carouselArea.Position = UDim2.new(0, 0, 0, 64)
			carouselArea.Size = UDim2.new(1, 0, 1, -195)
			detailsPanel.Size = UDim2.new(1, 0, 0, 100)
			detailsInfo.Size = UDim2.new(1, -180, 1, 0)
			detailsTitle.TextSize = 26
			detailsTitle.Size = UDim2.new(1, 0, 0, 28)
			detailsDesc.TextSize = 16
			detailsDesc.Size = UDim2.new(1, 0, 0, 40)
			playBtn.Size = UDim2.new(0, 160, 0, 48)
			playBtnLabel.TextSize = 25
		end

		updateArrowStates()
	end

	local resizeConn = rootFrame:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateResponsiveLayout)
	updateResponsiveLayout()

	-- Select Chapter 1 by default initially
	selectChapter(1, true)

	-- ─────────────────────────────────────────────────────────────────────────
	-- Instance Interface & Lifecycle
	-- ─────────────────────────────────────────────────────────────────────────
	local selfObj = {} :: ChapterSelectViewInstance
	selfObj.Frame = rootFrame

	local function resetPlayButton()
		isPlayDebounced = false
		playBtnLabel.Text = "PLAY"
		playBtn.BackgroundColor3 = Constants.THEME.COLOR_BUTTON_START_BG
	end

	local function prepareForShow()
		resetPlayButton()
		scrollingFrame.CanvasPosition = Vector2.new(0, 0)
		task.defer(function()
			updateArrowStates()
			scrollToCard(selectedChapterId, true)
		end)
		task.spawn(function()
			refreshUnlockedCards()
		end)
	end

	function selfObj:ResetPlayButton()
		resetPlayButton()
	end

	function selfObj:PrepareForShow()
		prepareForShow()
	end

	function selfObj:RefreshUnlockedChapters()
		task.spawn(function()
			refreshUnlockedCards()
		end)
	end

	function selfObj:Show()
		rootFrame.Visible = true
		rootFrame.Position = UDim2.new(0, 0, 0, 0)
		prepareForShow()
	end

	function selfObj:Hide()
		resetPlayButton()
		rootFrame.Visible = false
	end

	function selfObj:SelectChapter(chapterId: number)
		selectChapter(chapterId)
	end

	function selfObj:Destroy()
		if mouseWheelConn then mouseWheelConn:Disconnect() end
		if resizeConn then resizeConn:Disconnect() end
		if canvasPosConn then canvasPosConn:Disconnect() end
		if canvasSizeConn then canvasSizeConn:Disconnect() end
		if windowSizeConn then windowSizeConn:Disconnect() end
		rootFrame:Destroy()
	end

	return selfObj
end

return table.freeze(ChapterSelectView)
