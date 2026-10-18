--!strict
--[[
	MenuController.luau
	Client-side controller managing the Main Menu interface.
	- Builds MenuGui and all views dynamically in LocalPlayer.PlayerGui
	- Complete diagnostics on ScreenGui and MainMenuFrame properties
	- Looping cinematic camera drift strictly facing MenuCameraTarget (never the sky)
	- Volume settings, audio fading, and exit confirmation dialog
--]]

print("[MenuController] Module loading...")

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Note: Roblox's core top bar (logo + hamburger) CANNOT be hidden; only game-specific
-- overlays (Chat, PlayerList, Backpack, EmotesMenu) can be toggled.
-- IgnoreGuiInset = true is kept on MenuGui so the background is full-bleed behind the bar.
-- Content text is protected by explicit top-safe-area padding (see MainMenuView).
local HIDEABLE_CORE_GUI_TYPES = {
	Enum.CoreGuiType.Chat,
	Enum.CoreGuiType.PlayerList,
	Enum.CoreGuiType.Backpack,
	Enum.CoreGuiType.EmotesMenu,
}

local function setCoreGuiEnabled(enabled: boolean)
	task.spawn(function()
		for _, guiType in ipairs(HIDEABLE_CORE_GUI_TYPES) do
			-- In Roblox Studio, keep Chat enabled so debug commands (/unlock, /resetsave) can be tested
			if guiType == Enum.CoreGuiType.Chat and RunService:IsStudio() and not enabled then
				continue
			end

			local attempts = 0
			while attempts < 15 do
				local ok = pcall(function()
					StarterGui:SetCoreGuiEnabled(guiType, enabled)
				end)
				if ok then break end
				attempts += 1
				task.wait(0.2)
			end
		end
		print(string.format("[MenuController] Game overlays enabled=%s (Studio Chat preserved: %s).",
			tostring(enabled), tostring(RunService:IsStudio())))
	end)
end

-- Safe Shared access with timeout
local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
if not Shared then
	error("[MenuController] FATAL: ReplicatedStorage.Shared not found within 15s")
end

local Constants = require(Shared:WaitForChild("Constants"))
local Remotes = require(Shared:WaitForChild("Remotes"))
print("[MenuController] Shared modules required OK.")

-- UI sub-modules
local StarterPlayerScripts = script.Parent.Parent
local UI = StarterPlayerScripts:WaitForChild("ui", 15)
if not UI then
	error("[MenuController] FATAL: ui folder not found in StarterPlayerScripts within 15s")
end
print("[MenuController] ui folder found.")

local Theme = require(UI:WaitForChild("Theme"))
local MainMenuView = require(UI:WaitForChild("MainMenuView"))
local OptionsView = require(UI:WaitForChild("OptionsView"))
local CreditsView = require(UI:WaitForChild("CreditsView"))
local ChapterSelectView = require(UI:WaitForChild("ChapterSelectView"))
local Dialog = require(UI:WaitForChild("Dialog"))
print("[MenuController] UI modules required OK.")

local player = Players.LocalPlayer
local camera: Camera = workspace.CurrentCamera

local MenuController = {}
MenuController.__index = MenuController

local isMenuOpen = false
local isDrifting = false
local currentActiveCameraTween: Tween? = nil
local mainViewInstance: any = nil
local optionsViewInstance: any = nil
local creditsViewInstance: any = nil
local chapterSelectViewInstance: any = nil
local menuGui: ScreenGui? = nil
local fadeGui: ScreenGui? = nil
local fadeFrame: Frame? = nil
local isEnteringGameplay = false
local isReturningToMenu = false
local cameraTypeConn: RBXScriptConnection? = nil
local characterAddedConn: RBXScriptConnection? = nil
local menuSound: Sound? = nil
local currentMusicVolume = Constants.DEFAULT_SETTINGS.MusicVolume
local currentSfxVolume = Constants.DEFAULT_SETTINGS.SfxVolume

-- Screen Transition State & Constants (Phase 3 Step A)
local SLIDE_OFFSET_PX = 24
local TRANSITION_DURATION = 0.35
local TRANSITION_TWEEN_INFO = TweenInfo.new(
	TRANSITION_DURATION,
	Enum.EasingStyle.Quint,
	Enum.EasingDirection.Out
)

local isTransitioning = false
local isChapterSelectOpen = false
local currentTransitionSessionId = 0
local activeScreenTweens: { [Instance]: { Tween } } = {}
local screenDescendantsList: { [GuiObject]: { Instance } } = {}
local instancePropCache: { [Instance]: { [string]: number } } = {}
local inputBeganConn: RBXScriptConnection? = nil
local openChapterSelect: () -> ()
local returnToMainMenu: () -> ()

--[[
	Full-screen black fade overlay (DisplayOrder = 100)
	Provides cinematic, glitch-free transitions between Menu and Gameplay states.
--]]
local function ensureFadeGui(): Frame
	if fadeFrame and fadeGui and fadeGui.Parent then
		return fadeFrame
	end

	local playerGui = player:WaitForChild("PlayerGui", 10)
	if not playerGui then
		error("[MenuController] PlayerGui not available for FadeGui")
	end

	local existing = playerGui:FindFirstChild("MenuFadeGui")
	if existing then existing:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "MenuFadeGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 100
	gui.IgnoreGuiInset = true
	gui.Enabled = true
	gui.Parent = playerGui

	local frame = Instance.new("Frame")
	frame.Name = "FadeFrame"
	frame.Size = UDim2.fromScale(1, 1)
	frame.Position = UDim2.fromScale(0, 0)
	frame.BackgroundColor3 = Color3.new(0, 0, 0)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.ZIndex = 100
	frame.Parent = gui

	fadeGui = gui
	fadeFrame = frame
	return frame
end

local activeFadeTween: Tween? = nil

local function fadeToBlack(duration: number?): Tween
	local frame = ensureFadeGui()
	if activeFadeTween then
		activeFadeTween:Cancel()
		activeFadeTween = nil
	end

	local d = duration or 0.5
	local tw = TweenService:Create(frame, TweenInfo.new(d, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		BackgroundTransparency = 0,
	})
	activeFadeTween = tw
	tw:Play()
	tw.Completed:Wait()
	if activeFadeTween == tw then
		activeFadeTween = nil
	end
	return tw
end

local function fadeInFromBlack(duration: number?): Tween
	local frame = ensureFadeGui()
	if activeFadeTween then
		activeFadeTween:Cancel()
		activeFadeTween = nil
	end

	local d = duration or 0.5
	local tw = TweenService:Create(frame, TweenInfo.new(d, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		BackgroundTransparency = 1,
	})
	activeFadeTween = tw
	tw:Play()
	tw.Completed:Wait()
	if activeFadeTween == tw then
		activeFadeTween = nil
	end
	return tw
end

function MenuController:FadeToBlack(duration: number?): Tween
	return fadeToBlack(duration)
end

function MenuController:FadeFromBlack(duration: number?): Tween
	return fadeInFromBlack(duration)
end

print("[MenuController] Module loaded successfully.")

-- ─────────────────────────────────────────────────────────────────────────────
-- Private helpers
-- ─────────────────────────────────────────────────────────────────────────────

local function setupMenuMusic(): Sound
	local existing = SoundService:FindFirstChild("MenuMusic")
	if existing and existing:IsA("Sound") then
		return existing :: Sound
	end
	local sound = Instance.new("Sound")
	sound.Name = "MenuMusic"
	sound.SoundId = Constants.AUDIO.MENU_MUSIC_ID
	sound.Looped = true
	sound.Volume = 0
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.Parent = SoundService
	return sound
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Lifecycle
-- ─────────────────────────────────────────────────────────────────────────────

function MenuController:Init()
	print("[MenuController] Init() called.")
	menuSound = setupMenuMusic()

	-- Fetch saved settings from server in background (non-blocking)
	task.spawn(function()
		local ok, result = pcall(function()
			local fn = Remotes.GetRemoteFunction(Constants.REMOTES.GET_SETTINGS)
			return fn:InvokeServer()
		end)
		if ok and typeof(result) == "table" then
			currentMusicVolume = result.MusicVolume or currentMusicVolume
			currentSfxVolume = result.SfxVolume or currentSfxVolume
			print(string.format("[MenuController] Settings loaded: Music=%.2f SFX=%.2f", currentMusicVolume, currentSfxVolume))
		else
			print("[MenuController] Using default settings (server fetch failed or no data yet).")
		end
	end)
end

function MenuController:Start()
	print("[MenuController] Start() called.")

	-- 1. Acquire LocalPlayer.PlayerGui
	local playerGui = player:WaitForChild("PlayerGui", 10)
	if not playerGui then
		warn("[MenuController] FATAL: PlayerGui not found within 10s!")
		return
	end
	print("[MenuController] PlayerGui acquired.")

	-- 2. Build ScreenGui cleanly in code directly into PlayerGui
	-- Clean up any existing stale instance first
	local existing = playerGui:FindFirstChild("MenuGui")
	if existing then
		existing:Destroy()
	end

	local newGui = Instance.new("ScreenGui")
	newGui.Name = "MenuGui"
	newGui.Enabled = true
	newGui.ResetOnSpawn = false
	newGui.IgnoreGuiInset = true
	newGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	newGui.DisplayOrder = 10
	newGui.Parent = playerGui
	menuGui = newGui

	-- 3. Build UI views inside MenuGui
	print("[MenuController] Building UI components inside MenuGui...")
	self:BuildUI(menuGui)

	-- 4. Open Menu
	print("[MenuController] Opening main menu...")
	self:OpenMenu()

	-- 5. Diagnostic Prints
	local topInset, bottomInset = GuiService:GetGuiInset()
	print(string.format("[MenuController] GuiService:GetGuiInset() -> TopLeft: %s (Top=%dpx), BottomRight: %s",
		tostring(topInset),
		topInset.Y,
		tostring(bottomInset)
	))
	print(string.format("[MenuController] ScreenGui Name: %s, Parent: %s, Enabled: %s, DisplayOrder: %d, IgnoreGuiInset: %s",
		menuGui.Name,
		menuGui.Parent and menuGui.Parent.Name or "nil",
		tostring(menuGui.Enabled),
		menuGui.DisplayOrder,
		tostring(menuGui.IgnoreGuiInset)
	))

	task.defer(function()
		local rootFrame = mainViewInstance and mainViewInstance.Frame
		if rootFrame then
			print(string.format("[MenuController] MainMenuFrame Visible: %s, AbsoluteSize: %s, AbsolutePosition: %s",
				tostring(rootFrame.Visible),
				tostring(rootFrame.AbsoluteSize),
				tostring(rootFrame.AbsolutePosition)
			))
		else
			warn("[MenuController] MainMenuFrame not found in mainViewInstance!")
		end

		local childrenNames = {}
		for _, child in ipairs(playerGui:GetChildren()) do
			table.insert(childrenNames, string.format("%s (%s)", child.Name, child.ClassName))
		end
		print(string.format("[MenuController] PlayerGui children (%d): %s",
			#childrenNames,
			table.concat(childrenNames, ", ")
		))
	end)

	-- 6. Keyboard & Gamepad Input Navigation (Escape and Gamepad B as BACK while Chapter Select is open)
	if not inputBeganConn then
		inputBeganConn = UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
			if gameProcessed then
				return
			end

			if not isChapterSelectOpen then
				return
			end

			if input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB then
				print(string.format("[MenuController] BACK triggered via input (%s).", input.KeyCode.Name))
				returnToMainMenu()
			end
		end)
	end

	-- 7. Persistent CharacterAdded listener to ensure camera returns to Custom on gameplay respawn
	player.CharacterAdded:Connect(function(newChar)
		if not isMenuOpen and not isDrifting then
			task.wait(0.1)
			camera = workspace.CurrentCamera or camera
			if camera then
				camera.CameraType = Enum.CameraType.Custom
				local hum = newChar:WaitForChild("Humanoid", 5) :: Humanoid?
				if hum then
					camera.CameraSubject = hum
				end
			end
			print("[MenuController] Character respawned in gameplay: CameraType restored to Custom.")
		end
	end)

	print("[MenuController] Start() complete - menu should be visible.")
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Smooth Screen Transitions (Phase 3 Step A)
-- ─────────────────────────────────────────────────────────────────────────────

local function cancelScreenTween(target: Instance)
	local tweenList = activeScreenTweens[target]
	if tweenList then
		for _, tw in ipairs(tweenList) do
			tw:Cancel()
		end
		activeScreenTweens[target] = nil
	end
end

--[[
	Walks root:GetDescendants() once on first use and caches each GuiObject's
	original BackgroundTransparency, TextTransparency, TextStrokeTransparency,
	ImageTransparency, and each UIStroke.Transparency.
	- Stored in instancePropCache keyed by instance.
	- Skips elements that are already fully transparent (== 1).
	- Does not tween ScrollingFrame scrollbars separately.
--]]
local function getOrBuildScreenCache(root: GuiObject): { Instance }
	local list = screenDescendantsList[root]
	if list then
		return list
	end

	list = {}
	local allInstances = root:GetDescendants()
	table.insert(allInstances, root)

	for _, inst in ipairs(allInstances) do
		local props: { [string]: number } = {}

		if inst:IsA("UIStroke") then
			if inst.Transparency < 1 then
				props["Transparency"] = inst.Transparency
			end
		elseif inst:IsA("GuiObject") then
			-- Background transparency (skip if already fully transparent)
			if inst.BackgroundTransparency < 1 then
				props["BackgroundTransparency"] = inst.BackgroundTransparency
			end

			-- Text elements
			if inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
				if inst.TextTransparency < 1 then
					props["TextTransparency"] = inst.TextTransparency
				end
				if inst.TextStrokeTransparency < 1 then
					props["TextStrokeTransparency"] = inst.TextStrokeTransparency
				end
			end

			-- Image elements (skip ScrollingFrame scrollbars separately)
			if (inst:IsA("ImageLabel") or inst:IsA("ImageButton")) and not inst:IsA("ScrollingFrame") then
				if inst.ImageTransparency < 1 then
					props["ImageTransparency"] = inst.ImageTransparency
				end
			end
		end

		if next(props) ~= nil then
			instancePropCache[inst] = props
			table.insert(list, inst)
		end
	end

	screenDescendantsList[root] = list
	return list
end

--[[
	Restores cached original values exactly so nothing is left slightly transparent.
--]]
local function restoreOriginalTransparencies(root: GuiObject)
	local list = getOrBuildScreenCache(root)
	for _, inst in ipairs(list) do
		local props = instancePropCache[inst]
		if props then
			for propName, origVal in pairs(props) do
				(inst :: any)[propName] = origVal
			end
		end
	end
end

--[[
	Sets all cached properties on root's descendants to an interpolated alpha immediately.
	alpha = 0: restored to original resting values
	alpha = 1: fully transparent
--]]
local function setScreenAlpha(root: GuiObject, alpha: number)
	local list = getOrBuildScreenCache(root)
	for _, inst in ipairs(list) do
		local props = instancePropCache[inst]
		if props then
			for propName, origVal in pairs(props) do
				if alpha <= 0 then
					(inst :: any)[propName] = origVal
				elseif alpha >= 1 then
					(inst :: any)[propName] = 1
				else
					(inst :: any)[propName] = origVal + (1 - origVal) * alpha
				end
			end
		end
	end
end

--[[
	Tweens each cached property from its original value toward 1, scaled by
	targetAlpha (0 = fully faded in / original values, 1 = fully faded out / transparent).
	Keeps every tween in activeScreenTweens[root] so cancelScreenTween() can cancel them all.
--]]
local function fadeScreen(root: GuiObject, targetAlpha: number, tweenInfo: TweenInfo): Tween?
	local list = getOrBuildScreenCache(root)
	local tweenList = activeScreenTweens[root]
	if not tweenList then
		tweenList = {}
		activeScreenTweens[root] = tweenList
	end

	local firstTween: Tween? = nil

	for _, inst in ipairs(list) do
		local props = instancePropCache[inst]
		if props then
			local goals: { [string]: any } = {}
			for propName, origVal in pairs(props) do
				local targetVal = if targetAlpha <= 0 then origVal else (origVal + (1 - origVal) * targetAlpha)
				goals[propName] = targetVal
			end

			local tw = TweenService:Create(inst, tweenInfo, goals)
			table.insert(tweenList, tw)
			tw:Play()

			if not firstTween then
				firstTween = tw
			end
		end
	end

	if firstTween then
		firstTween.Completed:Connect(function(state)
			if state == Enum.PlaybackState.Completed and targetAlpha <= 0 then
				restoreOriginalTransparencies(root)
			end
		end)
	else
		if targetAlpha <= 0 then
			restoreOriginalTransparencies(root)
		end
	end

	return firstTween
end

--[[
	Shared screen transition function for START and BACK.
	Animates outgoing and incoming Frames concurrently with overlap.
	- Direction "forward" (START: Main Menu -> Chapter Select):
	    Outgoing slides 0 -> -24px, fades out (targetAlpha = 1).
	    Incoming slides +24px -> 0, fades in (targetAlpha = 0).
	- Direction "backward" (BACK: Chapter Select -> Main Menu):
	    Outgoing slides 0 -> +24px, fades out (targetAlpha = 1).
	    Incoming slides -24px -> 0, fades in (targetAlpha = 0).
	- BACK is the exact mirror of START.
	- Duration: 0.35s with Enum.EasingStyle.Quint and Enum.EasingDirection.Out.
	- Outgoing screen is kept visible until its tweens complete.
	- Lock (isTransitioning) prevents re-entrance and logs warnings when locked.
	- Cancels any running tween on a screen before starting a new one.
--]]
local function transitionScreens(
	outgoingRoot: GuiObject,
	incomingRoot: GuiObject,
	direction: "forward" | "backward",
	onStarted: (() -> ())?,
	onCompleted: (() -> ())?
): boolean
	if isTransitioning then
		warn(string.format("[MenuController] Transition requested (%s) while locked (isTransitioning=true); ignoring.", direction))
		return false
	end

	isTransitioning = true
	currentTransitionSessionId += 1
	local sessionId = currentTransitionSessionId

	-- Cancel any tween still running on either screen
	cancelScreenTween(outgoingRoot)
	cancelScreenTween(incomingRoot)

	local sign = if direction == "forward" then 1 else -1
	local outgoingEndOffset = -sign * SLIDE_OFFSET_PX
	local incomingStartOffset = sign * SLIDE_OFFSET_PX

	-- Initialize active tween list for both screens
	activeScreenTweens[outgoingRoot] = {}
	activeScreenTweens[incomingRoot] = {}

	-- Setup incoming screen: position at start offset, alpha = 1 (fully faded out), visible
	incomingRoot.Position = UDim2.new(0, incomingStartOffset, 0, 0)
	setScreenAlpha(incomingRoot, 1)
	incomingRoot.Visible = true

	-- Ensure outgoing screen starts at resting position, alpha = 0 (visible), visible
	outgoingRoot.Position = UDim2.new(0, 0, 0, 0)
	setScreenAlpha(outgoingRoot, 0)
	outgoingRoot.Visible = true

	if onStarted then
		onStarted()
	end

	-- 1. Position tweens
	local outgoingPosTween = TweenService:Create(outgoingRoot, TRANSITION_TWEEN_INFO, {
		Position = UDim2.new(0, outgoingEndOffset, 0, 0),
	})
	table.insert(activeScreenTweens[outgoingRoot], outgoingPosTween)

	local incomingPosTween = TweenService:Create(incomingRoot, TRANSITION_TWEEN_INFO, {
		Position = UDim2.new(0, 0, 0, 0),
	})
	table.insert(activeScreenTweens[incomingRoot], incomingPosTween)

	-- 2. Per-element transparency tweens via fadeScreen
	fadeScreen(outgoingRoot, 1, TRANSITION_TWEEN_INFO)
	fadeScreen(incomingRoot, 0, TRANSITION_TWEEN_INFO)

	local completedCount = 0
	local hasTriggeredCompleted = false

	local function checkDone()
		if currentTransitionSessionId ~= sessionId then return end
		completedCount += 1
		if completedCount >= 2 and not hasTriggeredCompleted then
			hasTriggeredCompleted = true
			isTransitioning = false
			activeScreenTweens[outgoingRoot] = nil
			activeScreenTweens[incomingRoot] = nil
			if onCompleted then
				onCompleted()
			end
		end
	end

	local outgoingConn: RBXScriptConnection? = nil
	outgoingConn = outgoingPosTween.Completed:Connect(function(state)
		if outgoingConn then
			outgoingConn:Disconnect()
			outgoingConn = nil
		end
		if currentTransitionSessionId == sessionId then
			if state == Enum.PlaybackState.Completed then
				outgoingRoot.Visible = false
				checkDone()
			end
		end
	end)

	local incomingConn: RBXScriptConnection? = nil
	incomingConn = incomingPosTween.Completed:Connect(function(state)
		if incomingConn then
			incomingConn:Disconnect()
			incomingConn = nil
		end
		if currentTransitionSessionId == sessionId then
			if state == Enum.PlaybackState.Completed then
				restoreOriginalTransparencies(incomingRoot)
				checkDone()
			end
		end
	end)

	outgoingPosTween:Play()
	incomingPosTween:Play()

	-- Safety timeout fallback in case of unexpected thread interruption
	task.delay(TRANSITION_DURATION + 0.15, function()
		if currentTransitionSessionId == sessionId and not hasTriggeredCompleted then
			hasTriggeredCompleted = true
			warn("[MenuController] Transition safety timeout triggered; clearing lock.")
			isTransitioning = false
			outgoingRoot.Visible = false
			restoreOriginalTransparencies(incomingRoot)
			activeScreenTweens[outgoingRoot] = nil
			activeScreenTweens[incomingRoot] = nil
			if onCompleted then
				onCompleted()
			end
		end
	end)

	return true
end

openChapterSelect = function()
	if not mainViewInstance or not chapterSelectViewInstance then return end
	local controllers = script.Parent
	local ChapterSelectController = require(controllers:WaitForChild("ChapterSelectController"))

	transitionScreens(
		mainViewInstance.Frame,
		chapterSelectViewInstance.Frame,
		"forward",
		function()
			chapterSelectViewInstance:PrepareForShow()
			ChapterSelectController:OpenChapterSelect()
			isChapterSelectOpen = true
		end,
		function()
			print("[MenuController] Transition to Chapter Select completed.")
		end
	)
end

returnToMainMenu = function()
	if not mainViewInstance or not chapterSelectViewInstance then return end
	local controllers = script.Parent
	local ChapterSelectController = require(controllers:WaitForChild("ChapterSelectController"))

	transitionScreens(
		chapterSelectViewInstance.Frame,
		mainViewInstance.Frame,
		"backward",
		function()
			-- On leaving Chapter Select, reset PLAY button to "PLAY" and clear debounce
			chapterSelectViewInstance:ResetPlayButton()
			ChapterSelectController:CloseChapterSelect()
			isChapterSelectOpen = false
		end,
		function()
			print("[MenuController] Transition to Main Menu completed.")
		end
	)
end

-- ─────────────────────────────────────────────────────────────────────────────
-- UI Construction
-- ─────────────────────────────────────────────────────────────────────────────

function MenuController:BuildUI(gui: ScreenGui)
	local controllers = script.Parent
	local ChapterSelectController = require(controllers:WaitForChild("ChapterSelectController"))

	chapterSelectViewInstance = ChapterSelectView.Create(gui, {
		OnBack = function()
			print("[MenuController] ChapterSelect BACK pressed -> return to Main Menu.")
			returnToMainMenu()
		end,
		OnPlay = function(chapterId: number)
			print(string.format("Play chapter: %d", chapterId))
			ChapterSelectController:SelectChapter(chapterId)
		end,
	})

	mainViewInstance = MainMenuView.Create(gui, {
		OnStart = function()
			print("[MenuController] START pressed -> opening Chapter Select.")
			openChapterSelect()
		end,
		OnOptions = function()
			if isTransitioning then
				warn("[MenuController] Options requested while transition locked; ignoring.")
				return
			end
			print("[MenuController] OPTIONS pressed.")
			if mainViewInstance then mainViewInstance:Hide() end
			if optionsViewInstance then optionsViewInstance:Show() end
		end,
		OnCredits = function()
			if isTransitioning then
				warn("[MenuController] Credits requested while transition locked; ignoring.")
				return
			end
			print("[MenuController] CREDITS pressed.")
			if mainViewInstance then mainViewInstance:Hide() end
			if creditsViewInstance then creditsViewInstance:Show() end
		end,
		OnExit = function()
			if isTransitioning then
				warn("[MenuController] Exit requested while transition locked; ignoring.")
				return
			end
			print("[MenuController] EXIT pressed.")
			self:PromptExit()
		end,
	})

	optionsViewInstance = OptionsView.Create(gui, currentMusicVolume, currentSfxVolume, {
		OnBack = function()
			if optionsViewInstance then optionsViewInstance:Hide() end
			if mainViewInstance then
				restoreOriginalTransparencies(mainViewInstance.Frame)
				mainViewInstance:Show()
			end
		end,
		OnMusicVolumeChanged = function(volume: number)
			currentMusicVolume = volume
			if menuSound and isMenuOpen then
				menuSound.Volume = volume * Constants.AUDIO.DEFAULT_MUSIC_VOLUME
			end
		end,
		OnSfxVolumeChanged = function(volume: number)
			currentSfxVolume = volume
		end,
		OnSettingsCommitted = function(musicVol: number, sfxVol: number)
			currentMusicVolume = musicVol
			currentSfxVolume = sfxVol
			pcall(function()
				local ev = Remotes.GetRemoteEvent(Constants.REMOTES.UPDATE_SETTINGS)
				ev:FireServer({ MusicVolume = musicVol, SfxVolume = sfxVol, MasterVolume = 1.0 })
			end)
		end,
	})

	creditsViewInstance = CreditsView.Create(gui, {
		OnBack = function()
			if creditsViewInstance then creditsViewInstance:Hide() end
			if mainViewInstance then
				restoreOriginalTransparencies(mainViewInstance.Frame)
				mainViewInstance:Show()
			end
		end,
	})

	print("[MenuController] BuildUI() complete.")
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Menu Open / Close
-- ─────────────────────────────────────────────────────────────────────────────

function MenuController:OpenMenu()
	if isMenuOpen then return end
	isMenuOpen = true
	isChapterSelectOpen = false
	isTransitioning = false
	print("[MenuController] *** MENU IS NOW OPEN ***")

	-- Hide Roblox default top bar buttons while menu is open
	setCoreGuiEnabled(false)

	if mainViewInstance then
		cancelScreenTween(mainViewInstance.Frame)
		restoreOriginalTransparencies(mainViewInstance.Frame)
		mainViewInstance:Show()
	end
	if chapterSelectViewInstance then
		cancelScreenTween(chapterSelectViewInstance.Frame)
		chapterSelectViewInstance:Hide()
	end

	self:FadeMusic(true)
	self:StartCameraPan()
end

function MenuController:CloseMenu()
	if not isMenuOpen then return end
	isMenuOpen = false
	isChapterSelectOpen = false
	isTransitioning = false
	print("[MenuController] Menu closing.")

	-- Restore Roblox default top bar buttons when menu closes / chapter begins
	setCoreGuiEnabled(true)

	if mainViewInstance then
		cancelScreenTween(mainViewInstance.Frame)
		mainViewInstance:Hide()
	end
	if optionsViewInstance then optionsViewInstance:Hide() end
	if creditsViewInstance then creditsViewInstance:Hide() end
	if chapterSelectViewInstance then
		cancelScreenTween(chapterSelectViewInstance.Frame)
		chapterSelectViewInstance:Hide()
	end

	self:FadeMusic(false)
	self:StopCameraPan()
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Audio
-- ─────────────────────────────────────────────────────────────────────────────

function MenuController:FadeMusic(fadeIn: boolean)
	if not menuSound then return end

	local targetVol = fadeIn and (currentMusicVolume * Constants.AUDIO.DEFAULT_MUSIC_VOLUME) or 0
	if fadeIn then
		if not menuSound.IsPlaying then
			menuSound.Volume = 0
			menuSound:Play()
		end
		Theme.Tween(menuSound, { Volume = targetVol }, Constants.AUDIO.MUSIC_FADE_DURATION)
	else
		local t = Theme.Tween(menuSound, { Volume = 0 }, Constants.AUDIO.MUSIC_FADE_DURATION)
		t.Completed:Connect(function()
			if not isMenuOpen and menuSound then menuSound:Stop() end
		end)
	end
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Camera Pan & Gameplay Lifecycle Architecture
-- ─────────────────────────────────────────────────────────────────────────────

--[[
	=============================================================================
	CAMERA CONTROL ARCHITECTURE & LIFECYCLE STAGES
	=============================================================================
	STAGE 1: MAIN MENU & CHAPTER SELECT (Scripted Cinematic Drift)
	- Camera is set to Enum.CameraType.Scriptable.
	- Camera CFrame is controlled entirely by MenuController:StartCameraPan().
	- Circularly tweens along waypoints defined in workspace.MenuCameraPath.
	- CFrame strictly faces workspace.MenuCameraTarget at all times (never the sky).
	- cameraTypeConn and characterAddedConn ensure CameraType cannot be hijacked
	  or reset while the menu interface is active.

	STAGE 2: GAMEPLAY HANDOFF (Custom Player / Character Camera)
	- Triggered by MenuController:EnterGameplay().
	- isDrifting is set to false; active camera tweens are cancelled.
	- cameraTypeConn and characterAddedConn are explicitly disconnected so the
	  script never touches or forces the camera during gameplay.
	- The controller yields until the player's Character and Humanoid are spawned.
	- camera.CameraType is switched to Enum.CameraType.Custom, and camera.CameraSubject
	  is assigned to the spawned player's Humanoid.
	- Control is cleanly handed over to Roblox's default PlayerScripts camera controllers.

	STAGE 3: RETURN TO MENU (Cinematic Drift Restoration)
	- Triggered by MenuController:ReturnToMenu() upon chapter completion or mission abort.
	- Gameplay UI is hidden, MenuGui is re-enabled, and camera drift is restarted.
	- camera.CameraType is set back to Enum.CameraType.Scriptable.
	- Waypoint drift resumes facing MenuCameraTarget, and character connections are
	  re-bound to protect the menu camera against respawn interference.
	=============================================================================
--]]

-- Default circular fallback waypoints matching Workspace.MenuCameraPath (Point1 .. Point5)
local CIRCULAR_FALLBACK_WAYPOINTS: { Vector3 } = {
	Vector3.new(0, 20, 55),
	Vector3.new(48, 20, 20),
	Vector3.new(30, 20, -45),
	Vector3.new(-30, 20, -45),
	Vector3.new(-48, 20, 20),
}

--[[
	Extracts sorted waypoint Vector3 positions from a MenuCameraPath folder.
	Returns an empty table if fewer than 2 valid BasePart waypoints are present.
--]]
local function getWaypointsFromFolder(folder: Folder): { Vector3 }
	local parts: { BasePart } = {}
	for _, child in ipairs(folder:GetChildren()) do
		if child:IsA("BasePart") then
			table.insert(parts, child)
		end
	end
	if #parts < 2 then
		return {}
	end
	table.sort(parts, function(a, b)
		return (tonumber(string.match(a.Name, "%d+")) or 0) < (tonumber(string.match(b.Name, "%d+")) or 0)
	end)
	local positions: { Vector3 } = {}
	for _, part in ipairs(parts) do
		table.insert(positions, part.Position)
	end
	return positions
end

function MenuController:StartCameraPan()
	if isDrifting then return end
	isDrifting = true

	camera = workspace.CurrentCamera or workspace:FindFirstChildOfClass("Camera")
	if not camera then
		-- Defensive fallback in case CurrentCamera is still initializing
		task.spawn(function()
			while not workspace.CurrentCamera and isDrifting do
				task.wait()
			end
			if isDrifting then
				camera = workspace.CurrentCamera
				MenuController:StartCameraPan()
			end
		end)
		return
	end

	camera.CameraType = Enum.CameraType.Scriptable
	print("[MenuController] Camera set to Scriptable.")

	-- Keep camera locked to Scriptable while menu is active
	if not cameraTypeConn then
		cameraTypeConn = camera:GetPropertyChangedSignal("CameraType"):Connect(function()
			if isDrifting and camera.CameraType ~= Enum.CameraType.Scriptable then
				camera.CameraType = Enum.CameraType.Scriptable
			end
		end)
	end

	if not characterAddedConn then
		characterAddedConn = player.CharacterAdded:Connect(function()
			if isDrifting then
				task.defer(function()
					camera.CameraType = Enum.CameraType.Scriptable
				end)
			end
		end)
	end

	-- 1. Determine focus target point (never look at the sky)
	local function getTargetPosition(): Vector3
		local targetPart = workspace:FindFirstChild("MenuCameraTarget") :: BasePart?
		return if targetPart then targetPart.Position else Vector3.new(0, 6, 0)
	end

	local targetPos = getTargetPosition()
	print(string.format("[MenuController] Camera target position: (%.1f, %.1f, %.1f)", targetPos.X, targetPos.Y, targetPos.Z))

	local function getLookAtCFrame(pointPos: Vector3): CFrame
		return CFrame.lookAt(pointPos, getTargetPosition())
	end

	-- 2. Check if real MenuCameraPath folder is already present in Workspace
	local pathFolder = workspace:FindFirstChild(Constants.CAMERA.PATH_FOLDER_NAME) :: Folder?
	local realPoints: { Vector3 } = if pathFolder then getWaypointsFromFolder(pathFolder) else {}

	local activeWaypoints: { Vector3 }
	local isUsingFallback = false

	if #realPoints >= 2 then
		activeWaypoints = realPoints
		print(string.format("[MenuController] Camera drift active across %d circular waypoints.", #activeWaypoints))
	else
		activeWaypoints = table.clone(CIRCULAR_FALLBACK_WAYPOINTS)
		isUsingFallback = true
		print(string.format("[MenuController] Camera drift active across %d circular waypoints (immediate fallback).", #activeWaypoints))
	end

	-- Set initial camera position facing the target immediately without yielding
	camera.CFrame = getLookAtCFrame(activeWaypoints[1])
	local currentIndex = 1

	local function driftToNext()
		if not isDrifting then return end
		currentIndex = (currentIndex % #activeWaypoints) + 1
		local targetPointPos = activeWaypoints[currentIndex]
		local targetCFrame = getLookAtCFrame(targetPointPos)

		local info = TweenInfo.new(
			Constants.CAMERA.DRIFT_WAYPOINT_TIME,
			Enum.EasingStyle.Sine,
			Enum.EasingDirection.InOut
		)
		currentActiveCameraTween = TweenService:Create(camera, info, { CFrame = targetCFrame })
		currentActiveCameraTween.Completed:Connect(function(state)
			if state == Enum.PlaybackState.Completed and isDrifting then
				driftToNext()
			end
		end)
		currentActiveCameraTween:Play()
	end

	driftToNext()

	-- If using fallback, check for real MenuCameraPath in the background for up to 5s without blocking
	if isUsingFallback then
		task.spawn(function()
			local startTime = os.clock()
			while isDrifting and isUsingFallback and (os.clock() - startTime) < 5 do
				local folder = workspace:FindFirstChild(Constants.CAMERA.PATH_FOLDER_NAME) :: Folder?
				if folder then
					local points = getWaypointsFromFolder(folder)
					if #points >= 2 then
						activeWaypoints = points
						isUsingFallback = false
						print(string.format("[MenuController] Real MenuCameraPath replicated with %d waypoints; transitioning drift smoothly.", #points))
						break
					end
				end
				task.wait(0.2)
			end
		end)
	end
end

function MenuController:StopCameraPan()
	isDrifting = false
	if currentActiveCameraTween then
		currentActiveCameraTween:Cancel()
		currentActiveCameraTween = nil
	end
	if cameraTypeConn then
		cameraTypeConn:Disconnect()
		cameraTypeConn = nil
	end
	if characterAddedConn then
		characterAddedConn:Disconnect()
		characterAddedConn = nil
	end

	camera = workspace.CurrentCamera or camera
	camera.CameraType = Enum.CameraType.Custom
	local char = player.Character
	if char then
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then camera.CameraSubject = hum end
	end
	print("[MenuController] Camera drift stopped and connections severed. Camera set to Custom.")
end

--[[
	Transitions the client cleanly from the menu into active gameplay:
	- Fades screen to solid black (0.4s) to conceal map loading and player spawning
	- Sets Visible = false on all menu view frames (MainMenuFrame, ChapterSelectFrame, etc.)
	- Stops camera drift completely and disconnects all menu camera hooks
	- Waits for player character and Humanoid (up to 5s timeout)
	- Binds camera.CameraType = Custom and camera.CameraSubject = Humanoid
	- Enables CoreGuis, default controls, and restores mouse behavior
	- Removes any temporary menu Lighting effects (BlurEffect, DepthOfFieldEffect)
	- Disables MenuGui (Enabled = false) to prevent input interception and rendering
	- Fades back in from black (0.4s)
--]]
function MenuController:EnterGameplay()
	if isEnteringGameplay then
		warn("[MenuController] EnterGameplay() already in progress; ignoring duplicate invocation.")
		return
	end
	isEnteringGameplay = true
	print("[MenuController] State change: Entering gameplay state (EnterGameplay)...")

	-- 1. Ensure screen is solid black (0.5s)
	if not fadeFrame or fadeFrame.BackgroundTransparency > 0.05 then
		fadeToBlack(0.5)
	end

	-- 2. Hide all menu view frames while black
	if mainViewInstance then
		cancelScreenTween(mainViewInstance.Frame)
		mainViewInstance:Hide()
	end
	if chapterSelectViewInstance then
		cancelScreenTween(chapterSelectViewInstance.Frame)
		chapterSelectViewInstance:ResetPlayButton()
		chapterSelectViewInstance:Hide()
	end
	if optionsViewInstance then optionsViewInstance:Hide() end
	if creditsViewInstance then creditsViewInstance:Hide() end

	isMenuOpen = false
	isChapterSelectOpen = false
	isTransitioning = false

	-- 3. Stop camera drift script completely
	self:StopCameraPan()

	-- 4. Wait for player character and Humanoid
	local char = player.Character
	if not char then
		local startWait = os.clock()
		while not char and (os.clock() - startWait) < 5 do
			char = player.Character
			if not char then
				task.wait(0.05)
			end
		end
	end

	local humanoid: Humanoid? = nil
	if char then
		humanoid = char:WaitForChild("Humanoid", 5) :: Humanoid?
	end

	-- 5. Restore camera to custom player control bound to humanoid
	camera = workspace.CurrentCamera or camera
	camera.CameraType = Enum.CameraType.Custom
	if humanoid then
		camera.CameraSubject = humanoid
		print(string.format("[MenuController] CameraSubject bound to Humanoid of %s.", char and char.Name or "Character"))
	else
		warn("[MenuController] Humanoid not found within 5s; camera set to Custom without subject.")
	end

	-- 6. Enable default controls, restore CoreGuis, restore mouse
	setCoreGuiEnabled(true)
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true

	-- 7. Remove any menu blur or depth of field in Lighting
	local Lighting = game:GetService("Lighting")
	for _, child in ipairs(Lighting:GetChildren()) do
		if (child:IsA("BlurEffect") or child:IsA("DepthOfFieldEffect")) and child.Name:find("Menu") then
			child:Destroy()
		end
	end

	-- 8. Stop menu audio
	self:FadeMusic(false)

	-- 9. Disable MenuGui (Enabled = false) so it doesn't consume input or draw
	if menuGui then
		menuGui.Enabled = false
	end

	-- 10. Fade back in from black over 0.5s
	fadeInFromBlack(0.5)

	isEnteringGameplay = false
	print("[MenuController] State change: Gameplay active. Player controls and camera engaged.")
end

--[[
	Transitions the client cleanly from active gameplay back to the main menu:
	- Fades screen to solid black (0.5s) to conceal map teardown and character destruction
	- Cleans up or disables gameplay UI (ObjectiveController, DialogueController)
	- Re-enables MenuGui (Enabled = true), displays MainMenuFrame, and restarts camera drift
	- Fades back in from black (0.5s)
--]]
function MenuController:ReturnToMenu()
	if isReturningToMenu then
		warn("[MenuController] ReturnToMenu() already in progress; ignoring duplicate invocation.")
		return
	end
	isReturningToMenu = true
	print("[MenuController] State change: Leaving gameplay, returning to main menu (ReturnToMenu)...")

	-- 1. Fade to black over 0.5s
	fadeToBlack(0.5)

	-- 2. Clean up or disable any gameplay UI
	local okObj, ObjectiveController = pcall(function()
		return require(script.Parent:WaitForChild("ObjectiveController"))
	end)
	if okObj and ObjectiveController then
		ObjectiveController:Hide()
	end

	local okDia, DialogueController = pcall(function()
		return require(script.Parent:WaitForChild("DialogueController"))
	end)
	if okDia and DialogueController then
		DialogueController:FinishDialogue(false)
	end

	-- 3. Enable MenuGui, show MainMenuFrame, reset camera drift
	if menuGui then
		menuGui.Enabled = true
	end

	if chapterSelectViewInstance then
		chapterSelectViewInstance:ResetPlayButton()
		chapterSelectViewInstance:Hide()
	end
	if optionsViewInstance then optionsViewInstance:Hide() end
	if creditsViewInstance then creditsViewInstance:Hide() end

	isMenuOpen = false
	isChapterSelectOpen = false
	isTransitioning = false

	self:OpenMenu()

	-- 4. Fade back in from black over 0.5s
	fadeInFromBlack(0.5)

	isReturningToMenu = false
	print("[MenuController] State change: Returned to main menu successfully. Drift active.")
end

function MenuController:ResetChapterSelectPlayButton()
	isTransitioning = false
	if chapterSelectViewInstance then
		chapterSelectViewInstance:ResetPlayButton()
	end
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Exit Dialog
-- ─────────────────────────────────────────────────────────────────────────────

function MenuController:PromptExit()
	if menuGui then
		Dialog.ShowExitConfirm(menuGui)
	end
end

return MenuController
