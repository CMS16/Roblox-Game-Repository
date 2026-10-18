--!strict
--[[
	ChapterSelectController.luau
	Client-side controller managing:
	- Querying GetProgress RemoteFunction to determine unlocked player progress
	- Guarantees Chapter 1 is always unlocked with a 3-second fallback timeout
	- Launching chapter play requests to ChapterService via PlayChapter RemoteFunction
	- Simple loading screen and chapter end screen presentations
	- Returning cleanly to the main menu upon chapter completion
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Constants = require(Shared:WaitForChild("Constants"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local ChapterData = require(Shared:WaitForChild("ChapterData"))

local ObjectiveController = require(script.Parent:WaitForChild("ObjectiveController"))

type ChapterInfo = Types.ChapterInfo

local ChapterSelectController = {}
ChapterSelectController.__index = ChapterSelectController

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local isOpen = false
local isRequestingPlay = false
local cachedUnlockedChapters: { [number]: boolean } = { [1] = true }

-- UI Instances for Loading and End screens
local lifecycleGui: ScreenGui? = nil
local loadingFrame: Frame? = nil
local loadingTitleLabel: TextLabel? = nil
local endFrame: Frame? = nil
local endCardFrame: Frame? = nil
local endCardStroke: UIStroke? = nil
local endCardAccentBar: Frame? = nil
local endPreheaderLabel: TextLabel? = nil
local endTitleLabel: TextLabel? = nil
local endSummaryLabel: TextLabel? = nil
local endNextChapterLabel: TextLabel? = nil
local endContinueButton: TextButton? = nil

local isEndCardActive = false
local endInputConn: RBXScriptConnection? = nil
local endSafetyTimerThread: thread? = nil
local hasPressedContinue = false

local handleContinuePressed: () -> ()

--[[
	Constructs the simple loading screen and chapter end screen inside PlayerGui.
--]]
local function buildLifecycleScreens()
	local existing = playerGui:FindFirstChild("ChapterLifecycleGui")
	if existing then existing:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "ChapterLifecycleGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 110 -- Above MenuFadeGui (100) so end card renders over black fade
	gui.IgnoreGuiInset = true
	gui.Enabled = true
	gui.Parent = playerGui

	-- 1. Loading Screen Frame
	local loadScreen = Instance.new("Frame")
	loadScreen.Name = "LoadingScreen"
	loadScreen.Size = UDim2.fromScale(1, 1)
	loadScreen.Position = UDim2.fromScale(0, 0)
	loadScreen.BackgroundColor3 = Constants.THEME.COLOR_BACKGROUND_DARK
	loadScreen.BackgroundTransparency = 0.05
	loadScreen.BorderSizePixel = 0
	loadScreen.Visible = false
	loadScreen.ZIndex = 60
	loadScreen.Parent = gui

	local loadContainer = Instance.new("Frame")
	loadContainer.Name = "LoadContainer"
	loadContainer.AnchorPoint = Vector2.new(0.5, 0.5)
	loadContainer.Position = UDim2.fromScale(0.5, 0.5)
	loadContainer.Size = UDim2.new(0, 480, 0, 160)
	loadContainer.BackgroundTransparency = 1
	loadContainer.Parent = loadScreen

	local loadTag = Instance.new("TextLabel")
	loadTag.Name = "LoadTag"
	loadTag.Size = UDim2.new(1, 0, 0, 20)
	loadTag.Position = UDim2.new(0, 0, 0, 10)
	loadTag.BackgroundTransparency = 1
	loadTag.Font = Constants.THEME.FONT_PREHEADER
	loadTag.TextSize = 13
	loadTag.TextColor3 = Constants.THEME.COLOR_ACCENT
	loadTag.Text = "[CLASSIFIED ARCHIVE // INITIALIZING MISSION]"
	loadTag.Parent = loadContainer

	local loadTitle = Instance.new("TextLabel")
	loadTitle.Name = "LoadTitle"
	loadTitle.Size = UDim2.new(1, 0, 0, 44)
	loadTitle.Position = UDim2.new(0, 0, 0, 36)
	loadTitle.BackgroundTransparency = 1
	loadTitle.Font = Constants.THEME.FONT_TITLE
	loadTitle.TextSize = 36
	loadTitle.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	loadTitle.Text = "LOADING CHAPTER..."
	loadTitle.Parent = loadContainer
	loadingTitleLabel = loadTitle

	local loadStatus = Instance.new("TextLabel")
	loadStatus.Name = "LoadStatus"
	loadStatus.Size = UDim2.new(1, 0, 0, 24)
	loadStatus.Position = UDim2.new(0, 0, 0, 88)
	loadStatus.BackgroundTransparency = 1
	loadStatus.Font = Constants.THEME.FONT_BODY
	loadStatus.TextSize = 14
	loadStatus.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
	loadStatus.Text = "ESTABLISHING SECURE PROTOCOL..."
	loadStatus.Parent = loadContainer

	loadingFrame = loadScreen

	-- 2. End Screen Frame (renders transparent full-bleed frame over solid black fade)
	local endScreen = Instance.new("Frame")
	endScreen.Name = "EndScreen"
	endScreen.Size = UDim2.fromScale(1, 1)
	endScreen.Position = UDim2.fromScale(0, 0)
	endScreen.BackgroundTransparency = 1
	endScreen.BorderSizePixel = 0
	endScreen.Visible = false
	endScreen.ZIndex = 65
	endScreen.Parent = gui

	-- Centered End Card panel matching menu & HUD styling
	local endCard = Instance.new("Frame")
	endCard.Name = "EndCard"
	endCard.AnchorPoint = Vector2.new(0.5, 0.5)
	endCard.Position = UDim2.new(0.5, 0, 0.5, 0)
	endCard.Size = UDim2.new(0.5, 0, 0, 0)
	endCard.AutomaticSize = Enum.AutomaticSize.Y
	endCard.BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG
	endCard.BackgroundTransparency = 1
	endCard.BorderSizePixel = 0
	endCard.ZIndex = 66
	endCard.Parent = endScreen
	endCardFrame = endCard

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MinSize = Vector2.new(300, 0)
	sizeConstraint.MaxSize = Vector2.new(560, math.huge)
	sizeConstraint.Parent = endCard

	local cardCorner = Instance.new("UICorner")
	cardCorner.CornerRadius = UDim.new(0, 6)
	cardCorner.Parent = endCard

	local cardStroke = Instance.new("UIStroke")
	cardStroke.Name = "CardStroke"
	cardStroke.Color = Constants.THEME.COLOR_PANEL_BORDER
	cardStroke.Thickness = 1
	cardStroke.Transparency = 1
	cardStroke.Parent = endCard
	endCardStroke = cardStroke

	-- Card Inner Content Padding (about 28px all sides)
	local cardPadding = Instance.new("UIPadding")
	cardPadding.PaddingTop = UDim.new(0, 28)
	cardPadding.PaddingBottom = UDim.new(0, 28)
	cardPadding.PaddingLeft = UDim.new(0, 28)
	cardPadding.PaddingRight = UDim.new(0, 28)
	cardPadding.Parent = endCard

	local cardLayout = Instance.new("UIListLayout")
	cardLayout.SortOrder = Enum.SortOrder.LayoutOrder
	cardLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	cardLayout.VerticalAlignment = Enum.VerticalAlignment.Top
	cardLayout.Padding = UDim.new(0, 14)
	cardLayout.Parent = endCard

	-- 1. Thin amber accent line (a 3px high strip, 60% width, centred, inside the panel)
	local accentStrip = Instance.new("Frame")
	accentStrip.Name = "AccentStrip"
	accentStrip.LayoutOrder = 1
	accentStrip.Size = UDim2.new(0.6, 0, 0, 3)
	accentStrip.BackgroundColor3 = Constants.THEME.COLOR_ACCENT
	accentStrip.BackgroundTransparency = 1
	accentStrip.BorderSizePixel = 0
	accentStrip.ZIndex = 67
	accentStrip.Parent = endCard
	endCardAccentBar = accentStrip

	local stripCorner = Instance.new("UICorner")
	stripCorner.CornerRadius = UDim.new(0, 2)
	stripCorner.Parent = accentStrip

	-- 2. "CHAPTER COMPLETE" preheader
	local endPre = Instance.new("TextLabel")
	endPre.Name = "EndPreheader"
	endPre.LayoutOrder = 2
	endPre.Size = UDim2.new(1, 0, 0, 0)
	endPre.AutomaticSize = Enum.AutomaticSize.Y
	endPre.BackgroundTransparency = 1
	endPre.Font = Constants.THEME.FONT_PREHEADER
	endPre.TextSize = 13
	endPre.TextColor3 = Constants.THEME.COLOR_ACCENT
	endPre.Text = "CHAPTER COMPLETE"
	endPre.TextWrapped = true
	endPre.TextXAlignment = Enum.TextXAlignment.Center
	endPre.TextTransparency = 1
	endPre.ZIndex = 67
	endPre.Parent = endCard
	endPreheaderLabel = endPre

	local preConstraint = Instance.new("UITextSizeConstraint")
	preConstraint.MinTextSize = 10
	preConstraint.MaxTextSize = 14
	preConstraint.Parent = endPre

	-- 3. Chapter title from ChapterData
	local endTitle = Instance.new("TextLabel")
	endTitle.Name = "EndTitle"
	endTitle.LayoutOrder = 3
	endTitle.Size = UDim2.new(1, 0, 0, 0)
	endTitle.AutomaticSize = Enum.AutomaticSize.Y
	endTitle.BackgroundTransparency = 1
	endTitle.Font = Constants.THEME.FONT_TITLE
	endTitle.TextSize = 28
	endTitle.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	endTitle.Text = "CHAPTER COMPLETE"
	endTitle.TextWrapped = true
	endTitle.TextXAlignment = Enum.TextXAlignment.Center
	endTitle.TextTransparency = 1
	endTitle.ZIndex = 67
	endTitle.Parent = endCard
	endTitleLabel = endTitle

	local titleConstraint = Instance.new("UITextSizeConstraint")
	titleConstraint.MinTextSize = 18
	titleConstraint.MaxTextSize = 32
	titleConstraint.Parent = endTitle

	-- 4. Placeholder line: "[PLACEHOLDER: chapter summary]"
	local endSummary = Instance.new("TextLabel")
	endSummary.Name = "EndSummary"
	endSummary.LayoutOrder = 4
	endSummary.Size = UDim2.new(1, 0, 0, 0)
	endSummary.AutomaticSize = Enum.AutomaticSize.Y
	endSummary.BackgroundTransparency = 1
	endSummary.Font = Constants.THEME.FONT_BODY
	endSummary.TextSize = 14
	endSummary.TextColor3 = Constants.THEME.COLOR_TEXT_SECONDARY
	endSummary.Text = "[PLACEHOLDER: chapter summary]"
	endSummary.TextWrapped = true
	endSummary.TextXAlignment = Enum.TextXAlignment.Center
	endSummary.TextTransparency = 1
	endSummary.ZIndex = 67
	endSummary.Parent = endCard
	endSummaryLabel = endSummary

	local summaryConstraint = Instance.new("UITextSizeConstraint")
	summaryConstraint.MinTextSize = 11
	summaryConstraint.MaxTextSize = 16
	summaryConstraint.Parent = endSummary

	-- 5. Next chapter line: "NEXT: <next chapter title> UNLOCKED"
	local endNext = Instance.new("TextLabel")
	endNext.Name = "EndNextChapter"
	endNext.LayoutOrder = 5
	endNext.Size = UDim2.new(1, 0, 0, 0)
	endNext.AutomaticSize = Enum.AutomaticSize.Y
	endNext.BackgroundTransparency = 1
	endNext.Font = Constants.THEME.FONT_BODY
	endNext.TextSize = 13
	endNext.TextColor3 = Constants.THEME.COLOR_ACCENT
	endNext.Text = ""
	endNext.TextWrapped = true
	endNext.TextXAlignment = Enum.TextXAlignment.Center
	endNext.TextTransparency = 1
	endNext.ZIndex = 67
	endNext.Parent = endCard
	endNextChapterLabel = endNext

	local nextConstraint = Instance.new("UITextSizeConstraint")
	nextConstraint.MinTextSize = 11
	nextConstraint.MaxTextSize = 15
	nextConstraint.Parent = endNext

	-- 6. Spacer before Continue button (16px)
	local spacer = Instance.new("Frame")
	spacer.Name = "Spacer"
	spacer.LayoutOrder = 6
	spacer.Size = UDim2.new(1, 0, 0, 16)
	spacer.BackgroundTransparency = 1
	spacer.ZIndex = 67
	spacer.Parent = endCard

	-- 7. [ CONTINUE ] Button (fixed height 44px, width 220px, inside the panel)
	local continueBtn = Instance.new("TextButton")
	continueBtn.Name = "ContinueButton"
	continueBtn.LayoutOrder = 7
	continueBtn.Size = UDim2.new(0, 220, 0, 44)
	continueBtn.BackgroundColor3 = Constants.THEME.COLOR_BUTTON_START_BG
	continueBtn.BackgroundTransparency = 1
	continueBtn.BorderSizePixel = 0
	continueBtn.Font = Constants.THEME.FONT_BUTTON
	continueBtn.TextSize = 15
	continueBtn.TextColor3 = Constants.THEME.COLOR_BUTTON_START_TEXT
	continueBtn.Text = "[ CONTINUE ]"
	continueBtn.TextTransparency = 1
	continueBtn.AutoButtonColor = false
	continueBtn.ZIndex = 68
	continueBtn.Parent = endCard
	endContinueButton = continueBtn

	local btnCorner = Instance.new("UICorner")
	btnCorner.CornerRadius = UDim.new(0, 4)
	btnCorner.Parent = continueBtn

	continueBtn.MouseEnter:Connect(function()
		if not hasPressedContinue and continueBtn.Active then
			TweenService:Create(continueBtn, TweenInfo.new(0.15), {
				BackgroundColor3 = Constants.THEME.COLOR_BUTTON_START_HOVER_BG,
			}):Play()
		end
	end)

	continueBtn.MouseLeave:Connect(function()
		if not hasPressedContinue and continueBtn.Active then
			TweenService:Create(continueBtn, TweenInfo.new(0.15), {
				BackgroundColor3 = Constants.THEME.COLOR_BUTTON_START_BG,
			}):Play()
		end
	end)

	continueBtn.Activated:Connect(function()
		handleContinuePressed()
	end)

	endFrame = endScreen
	lifecycleGui = gui
end

--[[
	Queries the server for the calling player's saved unlocked chapters.
--]]
function ChapterSelectController:GetUnlockedChapters(timeoutSeconds: number?): { [number]: boolean }
	local timeout = timeoutSeconds or 3.0
	local unlockedMap: { [number]: boolean } = { [1] = true }

	local ok, remote = pcall(function()
		return Remotes.GetRemoteFunction(Constants.REMOTES.GET_PROGRESS)
	end)

	if not ok or not remote then
		cachedUnlockedChapters = unlockedMap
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
	while not completed and elapsed < timeout do
		elapsed += task.wait(0.05)
	end

	if progressData and typeof(progressData.unlockedChapters) == "table" then
		unlockedMap = { [1] = true }
		for _, chId in ipairs(progressData.unlockedChapters) do
			if typeof(chId) == "number" then
				unlockedMap[chId] = true
			end
		end
	end

	unlockedMap[1] = true -- Rule: Chapter 1 is always unlocked
	cachedUnlockedChapters = unlockedMap
	return unlockedMap
end

--[[
	Checks if a given chapter ID is unlocked for the local player.
--]]
function ChapterSelectController:IsChapterUnlocked(chapterId: number): boolean
	if chapterId == 1 then
		return true
	end
	return cachedUnlockedChapters[chapterId] == true
end

function ChapterSelectController:Init()
	print("[ChapterSelectController] Initializing...")
	buildLifecycleScreens()

	-- Listen for ChapterLifecycle RemoteEvent
	task.spawn(function()
		local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 15)
		if not remotesFolder then return end

		local event = remotesFolder:WaitForChild("ChapterLifecycle", 15) :: RemoteEvent?
		if event and event:IsA("RemoteEvent") then
			event.OnClientEvent:Connect(function(payload: any)
				if typeof(payload) ~= "table" then return end
				self:HandleLifecycleState(payload)
			end)
			print("[ChapterSelectController] Hooked ChapterLifecycle remote.")
		end
	end)
end

function ChapterSelectController:Start()
	print("[ChapterSelectController] Starting...")

	-- Pre-fetch progress in background on startup
	task.spawn(function()
		self:GetUnlockedChapters(3.0)
	end)
end

handleContinuePressed = function()
	if hasPressedContinue then return end
	hasPressedContinue = true

	print("[EndScreen] Continue pressed")

	if endSafetyTimerThread then
		task.cancel(endSafetyTimerThread)
		endSafetyTimerThread = nil
	end

	if endInputConn then
		endInputConn:Disconnect()
		endInputConn = nil
	end

	if endContinueButton then
		endContinueButton.Active = false
		endContinueButton.AutoButtonColor = false
	end

	-- Tell the server through the ContinueFromChapter RemoteEvent
	local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	local continueEv = remotesFolder and remotesFolder:FindFirstChild("ContinueFromChapter") :: RemoteEvent?
	if continueEv then
		continueEv:FireServer()
	else
		warn("[ChapterSelectController] ContinueFromChapter RemoteEvent not found!")
	end

	-- Keep screen black and wait for server's "ReturnedToMenu"
end

--[[
	Handles client state transitions triggered by the server ChapterService.
--]]
function ChapterSelectController:HandleLifecycleState(payload: { State: string, ChapterId: number?, Title: string?, NextChapterId: number? })
	local state = payload.State
	print(string.format("[ChapterSelectController] Lifecycle state transition -> %s", tostring(state)))

	local MenuController = require(script.Parent:WaitForChild("MenuController"))

	if state == "Loading" then
		if loadingTitleLabel and payload.Title then
			loadingTitleLabel.Text = string.upper(payload.Title)
		end
		if loadingFrame then
			loadingFrame.Visible = true
		end
		ObjectiveController:Hide()

	elseif state == "Playing" then
		if loadingFrame then
			loadingFrame.Visible = false
		end
		isRequestingPlay = false

	elseif state == "Completed" then
		isEndCardActive = true
		hasPressedContinue = false

		-- 1. Freeze the player (WalkSpeed/JumpPower 0), hide objective HUD, return button, and dialogue box.
		-- Ignore M key and Esc leave shortcut during this sequence.
		local char = player.Character
		local humanoid = char and char:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.WalkSpeed = 0
			humanoid.JumpPower = 0
			humanoid.JumpHeight = 0
		end

		ObjectiveController:Hide()
		local okDia, DialogueController = pcall(function()
			return require(script.Parent:WaitForChild("DialogueController"))
		end)
		if okDia and DialogueController then
			DialogueController:FinishDialogue(false)
		end

		-- 2. Fade the screen to black over 0.8s using existing single fade overlay
		task.spawn(function()
			MenuController:FadeToBlack(0.8)

			-- 3. On the black screen show end card
			print("[EndScreen] Showing end card")

			local chapterId = payload.ChapterId or 1
			local chapterMeta = ChapterData.GetChapterById(chapterId)
			local chapterTitle = chapterMeta and string.upper(chapterMeta.title) or (payload.Title and string.upper(payload.Title) or "CHAPTER COMPLETE")

			if endTitleLabel then
				endTitleLabel.Text = chapterTitle
				endTitleLabel.TextTransparency = 1
			end

			if endPreheaderLabel then
				endPreheaderLabel.Text = "CHAPTER COMPLETE"
				endPreheaderLabel.TextTransparency = 1
			end

			if endSummaryLabel then
				endSummaryLabel.Text = "[PLACEHOLDER: chapter summary]"
				endSummaryLabel.TextTransparency = 1
			end

			if endNextChapterLabel then
				local nextId = payload.NextChapterId or (chapterMeta and chapterMeta.nextChapterId)
				if nextId then
					local nextMeta = ChapterData.GetChapterById(nextId)
					local nextTitle = nextMeta and string.upper(nextMeta.title) or string.format("CHAPTER %d", nextId)
					endNextChapterLabel.Text = string.format("NEXT: %s UNLOCKED", nextTitle)
					endNextChapterLabel.Visible = true
				else
					endNextChapterLabel.Text = ""
					endNextChapterLabel.Visible = false
				end
				endNextChapterLabel.TextTransparency = 1
			end

			if endContinueButton then
				endContinueButton.Active = true
				endContinueButton.AutoButtonColor = false
				endContinueButton.BackgroundTransparency = 1
				endContinueButton.TextTransparency = 1
			end

			if endCardFrame then
				endCardFrame.BackgroundTransparency = 1
			end
			if endCardStroke then
				endCardStroke.Transparency = 1
			end
			if endCardAccentBar then
				endCardAccentBar.BackgroundTransparency = 1
			end

			if endFrame then
				endFrame.Visible = true
			end

			-- Fade card in over 0.6s
			if endCardFrame then
				TweenService:Create(endCardFrame, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					BackgroundTransparency = 0.05,
				}):Play()
			end
			if endCardStroke then
				TweenService:Create(endCardStroke, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Transparency = 0.2,
				}):Play()
			end
			if endCardAccentBar then
				TweenService:Create(endCardAccentBar, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					BackgroundTransparency = 0,
				}):Play()
			end

			-- Text elements staggered by 0.15s using TweenService
			if endPreheaderLabel then
				TweenService:Create(endPreheaderLabel, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					TextTransparency = 0,
				}):Play()
			end

			task.delay(0.15, function()
				if isEndCardActive and endTitleLabel then
					TweenService:Create(endTitleLabel, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						TextTransparency = 0,
					}):Play()
				end
			end)

			task.delay(0.30, function()
				if isEndCardActive and endSummaryLabel then
					TweenService:Create(endSummaryLabel, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						TextTransparency = 0,
					}):Play()
				end
			end)

			task.delay(0.45, function()
				if isEndCardActive and endNextChapterLabel and endNextChapterLabel.Visible then
					TweenService:Create(endNextChapterLabel, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						TextTransparency = 0,
					}):Play()
				end
			end)

			task.delay(0.60, function()
				if isEndCardActive and endContinueButton then
					TweenService:Create(endContinueButton, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						BackgroundTransparency = 0,
						TextTransparency = 0,
					}):Play()
				end
			end)

			-- Keyboard and gamepad input listeners: Enter, KeypadEnter, Space
			local UserInputService = game:GetService("UserInputService")
			if endInputConn then
				endInputConn:Disconnect()
			end
			endInputConn = UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
				if not isEndCardActive or hasPressedContinue then return end
				if input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.KeypadEnter or input.KeyCode == Enum.KeyCode.Space then
					handleContinuePressed()
				end
			end)

			-- 4. Safety net: auto-continue after 90s of no input
			endSafetyTimerThread = task.delay(90, function()
				if isEndCardActive and not hasPressedContinue then
					print("[EndScreen] 90s safety timeout reached; auto-continuing.")
					handleContinuePressed()
				end
			end)
		end)

	elseif state == "ReturnedToMenu" then
		isEndCardActive = false
		hasPressedContinue = false

		if endSafetyTimerThread then
			task.cancel(endSafetyTimerThread)
			endSafetyTimerThread = nil
		end
		if endInputConn then
			endInputConn:Disconnect()
			endInputConn = nil
		end

		if endFrame then
			endFrame.Visible = false
		end
		if loadingFrame then
			loadingFrame.Visible = false
		end

		-- Restore player movement properties if character still exists
		local char = player.Character
		local humanoid = char and char:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.WalkSpeed = 16
			humanoid.JumpPower = 50
			humanoid.JumpHeight = 7.2
		end

		ObjectiveController:Hide()
		isRequestingPlay = false

		print("[EndScreen] Returned to menu")

		-- Restore main menu and camera drift via MenuController:ReturnToMenu()
		MenuController:ReturnToMenu()

		-- Refresh unlocked chapters so carousel updates
		self:GetUnlockedChapters(3.0)
	end
end

--[[
	Opens the horizontal chapter selection screen.
--]]
function ChapterSelectController:OpenChapterSelect()
	if isOpen then return end
	isOpen = true
	isRequestingPlay = false
	print("[ChapterSelectController] Opened chapter select.")
	self:RefreshCards()
end

--[[
	Closes the chapter selection screen.
--]]
function ChapterSelectController:CloseChapterSelect()
	if not isOpen then return end
	isOpen = false
	isRequestingPlay = false
	print("[ChapterSelectController] Closed chapter select.")
end

--[[
	Refreshes unlocked chapters from server and updates card states.
--]]
function ChapterSelectController:RefreshCards()
	local allChapters = ChapterData.GetAllChapters()
	print(string.format("[ChapterSelectController] Rendering %d chapters into carousel.", #allChapters))
	self:GetUnlockedChapters(3.0)
end

--[[
	Fires server request to load the selected chapter if unlocked.
	Includes:
	- 15-second timeout protection
	- Debounce and PLAY button reset on error/timeout/rejection
	- Smooth transition into gameplay via MenuController:EnterGameplay() on success
--]]
function ChapterSelectController:SelectChapter(chapterId: number)
	if isRequestingPlay then
		print(string.format("[ChapterSelectController] Ignoring duplicate play request for Chapter %d (debounced)", chapterId))
		return
	end
	isRequestingPlay = true
	print(string.format("[ChapterSelectController] State change: Requesting play for Chapter %d...", chapterId))

	task.spawn(function()
		local MenuController = require(script.Parent:WaitForChild("MenuController"))

		-- (1) Screen fades to black over 0.5s
		MenuController:FadeToBlack(0.5)

		-- (2) While fully black, server loads the map and character
		local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 15)
		if not remotesFolder then
			local reason = "Remotes folder not found in ReplicatedStorage"
			self:HandleLaunchFailure(chapterId, reason)
			return
		end

		local playFn = remotesFolder:WaitForChild("PlayChapter", 15) :: RemoteFunction?
		if not playFn or not playFn:IsA("RemoteFunction") then
			local reason = "PlayChapter RemoteFunction not found"
			self:HandleLaunchFailure(chapterId, reason)
			return
		end

		local completed = false
		local invokeOk = false
		local result: any = nil

		task.spawn(function()
			invokeOk, result = pcall(function()
				return playFn:InvokeServer(chapterId)
			end)
			completed = true
		end)

		local startTime = os.clock()
		while not completed and (os.clock() - startTime) < 15 do
			task.wait(0.05)
		end

		if not completed then
			local reason = "Server request timed out after 15 seconds"
			self:HandleLaunchFailure(chapterId, reason)
			return
		end

		if not invokeOk or result ~= true then
			local reason = if not invokeOk then tostring(result) else "Server rejected play request (chapter locked or failed to load)"
			self:HandleLaunchFailure(chapterId, reason)
			return
		end

		-- SUCCESS PATH: (3) & (4) EnterGameplay hides menus, sets camera, and fades in over 0.5s
		print(string.format("[ChapterSelectController] State change: Chapter %d launch confirmed by server. Entering gameplay...", chapterId))
		isRequestingPlay = false

		MenuController:EnterGameplay()
	end)
end

--[[
	Failure recovery path:
	- Resets button to "PLAY", clears debounce and isTransitioning
	- Fades back in over 0.5s and keeps player in menu
	- Warns the player with the failure reason
--]]
function ChapterSelectController:HandleLaunchFailure(chapterId: number, reason: string)
	isRequestingPlay = false

	if loadingFrame then
		loadingFrame.Visible = false
	end

	local MenuController = require(script.Parent:WaitForChild("MenuController"))
	MenuController:ResetChapterSelectPlayButton()
	MenuController:FadeFromBlack(0.5)

	warn(string.format("[ChapterSelectController] [LAUNCH FAILURE] Chapter %d could not be launched. Reason: %s",
		chapterId, reason))
end

--[[
	Returns true if the end card is currently active.
--]]
function ChapterSelectController:IsEndCardActive(): boolean
	return isEndCardActive
end

print("[ChapterSelectController] Module loaded.")

return ChapterSelectController
