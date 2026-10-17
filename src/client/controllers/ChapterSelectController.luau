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
local DialogueController = require(script.Parent:WaitForChild("DialogueController"))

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
local endTitleLabel: TextLabel? = nil
local endSubtitleLabel: TextLabel? = nil

--[[
	Constructs the simple loading screen and chapter end screen inside PlayerGui.
--]]
local function buildLifecycleScreens()
	local existing = playerGui:FindFirstChild("ChapterLifecycleGui")
	if existing then existing:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "ChapterLifecycleGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 60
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

	-- 2. End Screen Frame
	local endScreen = Instance.new("Frame")
	endScreen.Name = "EndScreen"
	endScreen.Size = UDim2.fromScale(1, 1)
	endScreen.Position = UDim2.fromScale(0, 0)
	endScreen.BackgroundColor3 = Constants.THEME.COLOR_BACKGROUND_DARK
	endScreen.BackgroundTransparency = 0.1
	endScreen.BorderSizePixel = 0
	endScreen.Visible = false
	endScreen.ZIndex = 65
	endScreen.Parent = gui

	local endContainer = Instance.new("Frame")
	endContainer.Name = "EndContainer"
	endContainer.AnchorPoint = Vector2.new(0.5, 0.5)
	endContainer.Position = UDim2.fromScale(0.5, 0.5)
	endContainer.Size = UDim2.new(0, 520, 0, 200)
	endContainer.BackgroundTransparency = 1
	endContainer.Parent = endScreen

	local endTag = Instance.new("TextLabel")
	endTag.Name = "EndTag"
	endTag.Size = UDim2.new(1, 0, 0, 20)
	endTag.Position = UDim2.new(0, 0, 0, 10)
	endTag.BackgroundTransparency = 1
	endTag.Font = Constants.THEME.FONT_PREHEADER
	endTag.TextSize = 14
	endTag.TextColor3 = Constants.THEME.COLOR_ACCENT
	endTag.Text = "[MISSION LOG ARCHIVED // RECORD UPDATED]"
	endTag.Parent = endContainer

	local endTitle = Instance.new("TextLabel")
	endTitle.Name = "EndTitle"
	endTitle.Size = UDim2.new(1, 0, 0, 48)
	endTitle.Position = UDim2.new(0, 0, 0, 36)
	endTitle.BackgroundTransparency = 1
	endTitle.Font = Constants.THEME.FONT_TITLE
	endTitle.TextSize = 42
	endTitle.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	endTitle.Text = "CHAPTER COMPLETE"
	endTitle.Parent = endContainer
	endTitleLabel = endTitle

	local endSub = Instance.new("TextLabel")
	endSub.Name = "EndSubtitle"
	endSub.Size = UDim2.new(1, 0, 0, 28)
	endSub.Position = UDim2.new(0, 0, 0, 90)
	endSub.BackgroundTransparency = 1
	endSub.Font = Constants.THEME.FONT_BODY
	endSub.TextSize = 15
	endSub.TextColor3 = Color3.fromRGB(180, 200, 190)
	endSub.Text = "PROGRESS PERSISTED // NEXT CHAPTER UNLOCKED"
	endSub.Parent = endContainer
	endSubtitleLabel = endSub

	local returnNotice = Instance.new("TextLabel")
	returnNotice.Name = "ReturnNotice"
	returnNotice.Size = UDim2.new(1, 0, 0, 20)
	returnNotice.Position = UDim2.new(0, 0, 0, 130)
	returnNotice.BackgroundTransparency = 1
	returnNotice.Font = Constants.THEME.FONT_BODY
	returnNotice.TextSize = 13
	returnNotice.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
	returnNotice.Text = "RETURNING TO COMMAND TERMINAL..."
	returnNotice.Parent = endContainer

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

	-- Initialize dependent Phase 5 controllers
	ObjectiveController:Init()
	DialogueController:Init()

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
	ObjectiveController:Start()
	DialogueController:Start()

	-- Pre-fetch progress in background on startup
	task.spawn(function()
		self:GetUnlockedChapters(3.0)
	end)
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
		ObjectiveController:Hide()
		if endTitleLabel and payload.Title then
			endTitleLabel.Text = string.format("%s COMPLETE", string.upper(payload.Title))
		end
		if endSubtitleLabel then
			if payload.NextChapterId then
				endSubtitleLabel.Text = string.format("PROGRESS PERSISTED // CHAPTER %d AUTHORIZED", payload.NextChapterId)
			else
				endSubtitleLabel.Text = "FINAL MISSION ARCHIVE COMPLETE // PROGRESS PERSISTED"
			end
		end
		if endFrame then
			endFrame.Visible = true
		end

	elseif state == "ReturnedToMenu" then
		if endFrame then
			endFrame.Visible = false
		end
		if loadingFrame then
			loadingFrame.Visible = false
		end
		ObjectiveController:Hide()
		isRequestingPlay = false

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

print("[ChapterSelectController] Module loaded.")

return ChapterSelectController
