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
		print(string.format("[MenuController] Game overlays (Chat/PlayerList/Backpack/EmotesMenu) enabled=%s.", tostring(enabled)))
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
local cameraTypeConn: RBXScriptConnection? = nil
local characterAddedConn: RBXScriptConnection? = nil
local menuSound: Sound? = nil
local currentMusicVolume = Constants.DEFAULT_SETTINGS.MusicVolume
local currentSfxVolume = Constants.DEFAULT_SETTINGS.SfxVolume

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

	print("[MenuController] Start() complete - menu should be visible.")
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
			if chapterSelectViewInstance then chapterSelectViewInstance:Hide() end
			if mainViewInstance then mainViewInstance:Show() end
			ChapterSelectController:CloseChapterSelect()
		end,
		OnPlay = function(chapterId: number)
			print(string.format("Play chapter: %d", chapterId))
			ChapterSelectController:SelectChapter(chapterId)
		end,
	})

	mainViewInstance = MainMenuView.Create(gui, {
		OnStart = function()
			print("[MenuController] START pressed -> opening Chapter Select.")
			if mainViewInstance then mainViewInstance:Hide() end
			if chapterSelectViewInstance then chapterSelectViewInstance:Show() end
			ChapterSelectController:OpenChapterSelect()
		end,
		OnOptions = function()
			print("[MenuController] OPTIONS pressed.")
			if mainViewInstance then mainViewInstance:Hide() end
			if optionsViewInstance then optionsViewInstance:Show() end
		end,
		OnCredits = function()
			print("[MenuController] CREDITS pressed.")
			if mainViewInstance then mainViewInstance:Hide() end
			if creditsViewInstance then creditsViewInstance:Show() end
		end,
		OnExit = function()
			print("[MenuController] EXIT pressed.")
			self:PromptExit()
		end,
	})

	optionsViewInstance = OptionsView.Create(gui, currentMusicVolume, currentSfxVolume, {
		OnBack = function()
			if optionsViewInstance then optionsViewInstance:Hide() end
			if mainViewInstance then mainViewInstance:Show() end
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
			if mainViewInstance then mainViewInstance:Show() end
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
	print("[MenuController] *** MENU IS NOW OPEN ***")

	-- Hide Roblox default top bar buttons while menu is open
	setCoreGuiEnabled(false)

	if mainViewInstance then
		mainViewInstance:Show()
	end

	self:FadeMusic(true)
	self:StartCameraPan()
end

function MenuController:CloseMenu()
	if not isMenuOpen then return end
	isMenuOpen = false
	print("[MenuController] Menu closing.")

	-- Restore Roblox default top bar buttons when menu closes / chapter begins
	setCoreGuiEnabled(true)

	if mainViewInstance then mainViewInstance:Hide() end
	if optionsViewInstance then optionsViewInstance:Hide() end
	if creditsViewInstance then creditsViewInstance:Hide() end
	if chapterSelectViewInstance then chapterSelectViewInstance:Hide() end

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
-- Camera Pan (Strictly facing MenuCameraTarget -- Never the sky)
-- ─────────────────────────────────────────────────────────────────────────────

function MenuController:StartCameraPan()
	if isDrifting then return end
	isDrifting = true

	-- Wait until workspace.CurrentCamera is valid
	while not workspace.CurrentCamera do
		task.wait()
	end
	camera = workspace.CurrentCamera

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
	local targetPart = workspace:FindFirstChild("MenuCameraTarget") :: BasePart?
	local targetPos = targetPart and targetPart.Position or Vector3.new(0, 6, 0)
	print(string.format("[MenuController] Camera target position: (%.1f, %.1f, %.1f)", targetPos.X, targetPos.Y, targetPos.Z))

	local function getLookAtCFrame(pointPos: Vector3): CFrame
		return CFrame.lookAt(pointPos, targetPos)
	end

	-- 2. Find and sort waypoints in MenuCameraPath
	local pathFolder = workspace:FindFirstChild(Constants.CAMERA.PATH_FOLDER_NAME)
	if not pathFolder then
		warn(string.format("[MenuController] Workspace.%s missing – using calculated fallback CFrame.", Constants.CAMERA.PATH_FOLDER_NAME))
		camera.CFrame = getLookAtCFrame(Vector3.new(0, 20, 55))
		return
	end

	local waypoints: { BasePart } = {}
	for _, child in ipairs(pathFolder:GetChildren()) do
		if child:IsA("BasePart") then
			table.insert(waypoints, child)
		end
	end

	table.sort(waypoints, function(a, b)
		return (tonumber(string.match(a.Name, "%d+")) or 0) < (tonumber(string.match(b.Name, "%d+")) or 0)
	end)

	if #waypoints < 2 then
		warn("[MenuController] Not enough waypoints in MenuCameraPath – using single point.")
		if #waypoints == 1 then
			camera.CFrame = getLookAtCFrame(waypoints[1].Position)
		else
			camera.CFrame = getLookAtCFrame(Vector3.new(0, 20, 55))
		end
		return
	end

	-- Set initial camera position facing the target
	camera.CFrame = getLookAtCFrame(waypoints[1].Position)
	local currentIndex = 1

	local function driftToNext()
		if not isDrifting then return end
		currentIndex = (currentIndex % #waypoints) + 1
		local targetPoint = waypoints[currentIndex]
		local targetCFrame = getLookAtCFrame(targetPoint.Position)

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
	print(string.format("[MenuController] Camera drift active across %d circular waypoints.", #waypoints))
end

function MenuController:StopCameraPan()
	isDrifting = false
	if currentActiveCameraTween then
		currentActiveCameraTween:Cancel()
		currentActiveCameraTween = nil
	end
	if cameraTypeConn then cameraTypeConn:Disconnect(); cameraTypeConn = nil end
	if characterAddedConn then characterAddedConn:Disconnect(); characterAddedConn = nil end

	camera.CameraType = Enum.CameraType.Custom
	local char = player.Character
	if char then
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then camera.CameraSubject = hum end
	end
	print("[MenuController] Camera restored to Custom.")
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
