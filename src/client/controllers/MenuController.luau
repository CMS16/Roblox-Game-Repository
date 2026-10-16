--!strict
--[[
	MenuController.luau
	Client-side controller managing the Main Menu interface:
	- Design A left-stacked interface (Title, Tagline, Start, Options, Credits, Exit)
	- Scripted looping camera drift across Workspace.MenuCameraPath
	- Looping background music with fade-in / fade-out in SoundService
	- Options panel with live Music & SFX sliders and SaveService networking
	- Credits panel with mandatory CC BY-SA 3.0 SCP attribution
	- Exit confirmation dialog with LocalPlayer:Kick
	- Responsive UI scaling across Desktop, Tablet, and Mobile
--]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Constants = require(Shared:WaitForChild("Constants"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local UI = script.Parent.Parent:WaitForChild("ui")
local Theme = require(UI:WaitForChild("Theme"))
local MainMenuView = require(UI:WaitForChild("MainMenuView"))
local OptionsView = require(UI:WaitForChild("OptionsView"))
local CreditsView = require(UI:WaitForChild("CreditsView"))
local Dialog = require(UI:WaitForChild("Dialog"))

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera or workspace:WaitForChild("Camera") :: Camera

local MenuController = {}
MenuController.__index = MenuController

local isMenuOpen = false
local isDrifting = false
local currentActiveCameraTween: Tween? = nil

-- View references
local mainViewInstance: any = nil
local optionsViewInstance: any = nil
local creditsViewInstance: any = nil
local menuGui: ScreenGui? = nil
local cameraTypeConn: RBXScriptConnection? = nil
local characterAddedConn: RBXScriptConnection? = nil

-- Audio state
local menuSound: Sound? = nil
local currentMusicVolume = Constants.DEFAULT_SETTINGS.MusicVolume
local currentSfxVolume = Constants.DEFAULT_SETTINGS.SfxVolume

--[[
	Ensures the MenuMusic Sound instance exists under SoundService and configures it.
--]]
local function setupMenuMusic(): Sound
	local sound = SoundService:FindFirstChild("MenuMusic") :: Sound?
	if not sound then
		sound = Instance.new("Sound")
		sound.Name = "MenuMusic"
		sound.SoundId = Constants.AUDIO.MENU_MUSIC_ID
		sound.Looped = true
		sound.Volume = 0
		sound.Parent = SoundService
	end
	return sound
end

function MenuController:Init()
	print("[MenuController] Initializing MenuController...")
	menuSound = setupMenuMusic()

	-- Fetch saved player settings from server (with graceful fallback)
	task.spawn(function()
		local success, savedSettings = pcall(function()
			local getSettingsFunc = Remotes.GetRemoteFunction(Constants.REMOTES.GET_SETTINGS)
			return getSettingsFunc:InvokeServer()
		end)
		if success and typeof(savedSettings) == "table" then
			currentMusicVolume = savedSettings.MusicVolume or currentMusicVolume
			currentSfxVolume = savedSettings.SfxVolume or currentSfxVolume
			print(string.format("[MenuController] Loaded settings: Music=%.2f, SFX=%.2f", currentMusicVolume, currentSfxVolume))
		else
			print("[MenuController] Using default audio settings.")
		end
	end)
end

function MenuController:Start()
	print("[MenuController] Starting MenuController...")
	
	-- Obtain or wait for the synced MenuGui inside PlayerGui
	local playerGui = player:WaitForChild("PlayerGui")
	menuGui = playerGui:WaitForChild("MenuGui", 10) :: ScreenGui?
	
	if not menuGui then
		-- Fallback creation if not replicated yet
		menuGui = Instance.new("ScreenGui")
		menuGui.Name = "MenuGui"
		menuGui.ResetOnSpawn = false
		menuGui.IgnoreGuiInset = true
		menuGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		menuGui.Parent = playerGui
	end

	-- Add responsive UIScale constraint for automatic device resolution scaling
	local uiScale = menuGui:FindFirstChild("MenuUIScale") :: UIScale?
	if not uiScale then
		uiScale = Instance.new("UIScale")
		uiScale.Name = "MenuUIScale"
		uiScale.Scale = 1.0
		uiScale.Parent = menuGui
	end

	self:BuildUI(menuGui)
	self:OpenMenu()
end

--[[
	Constructs the Main Menu, Options, and Credits UI views.
--]]
function MenuController:BuildUI(gui: ScreenGui)
	local controllers = script.Parent
	local ChapterSelectController = require(controllers:WaitForChild("ChapterSelectController"))

	-- 1. Main Menu View
	mainViewInstance = MainMenuView.Create(gui, {
		OnStart = function()
			print("[MenuController] Start button clicked -> Opening Chapter Select.")
			self:CloseMenu()
			ChapterSelectController:OpenChapterSelect()
		end,
		OnOptions = function()
			if mainViewInstance and optionsViewInstance then
				mainViewInstance:Hide()
				optionsViewInstance:Show()
			end
		end,
		OnCredits = function()
			if mainViewInstance and creditsViewInstance then
				mainViewInstance:Hide()
				creditsViewInstance:Show()
			end
		end,
		OnExit = function()
			self:PromptExit()
		end,
	})

	-- 2. Options View
	optionsViewInstance = OptionsView.Create(gui, currentMusicVolume, currentSfxVolume, {
		OnBack = function()
			if optionsViewInstance and mainViewInstance then
				optionsViewInstance:Hide()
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
			-- Fire RemoteEvent to SaveService on the server
			pcall(function()
				local updateEvent = Remotes.GetRemoteEvent(Constants.REMOTES.UPDATE_SETTINGS)
				updateEvent:FireServer({
					MusicVolume = musicVol,
					SfxVolume = sfxVol,
					MasterVolume = 1.0,
				})
			end)
		end,
	})

	-- 3. Credits View
	creditsViewInstance = CreditsView.Create(gui, {
		OnBack = function()
			if creditsViewInstance and mainViewInstance then
				creditsViewInstance:Hide()
				mainViewInstance:Show()
			end
		end,
	})
end

--[[
	Opens the main menu, fades in music, and begins camera drift.
--]]
function MenuController:OpenMenu()
	if isMenuOpen then return end
	isMenuOpen = true
	print("[MenuController] Main menu opened.")

	if mainViewInstance then
		mainViewInstance:Show()
	end

	self:FadeMusic(true)
	self:StartCameraPan()
end

--[[
	Closes the main menu, fades out music, and restores standard camera.
--]]
function MenuController:CloseMenu()
	if not isMenuOpen then return end
	isMenuOpen = false
	print("[MenuController] Main menu closed.")

	if mainViewInstance then
		mainViewInstance:Hide()
	end
	if optionsViewInstance then
		optionsViewInstance:Hide()
	end
	if creditsViewInstance then
		creditsViewInstance:Hide()
	end

	self:FadeMusic(false)
	self:StopCameraPan()
end

--[[
	Smoothly fades menu background music in or out.
--]]
function MenuController:FadeMusic(fadeIn: boolean)
	if not menuSound then return end

	local targetVolume = fadeIn and (currentMusicVolume * Constants.AUDIO.DEFAULT_MUSIC_VOLUME) or 0
	if fadeIn then
		if not menuSound.IsPlaying then
			menuSound.Volume = 0
			menuSound:Play()
		end
		Theme.Tween(menuSound, { Volume = targetVolume }, Constants.AUDIO.MUSIC_FADE_DURATION)
	else
		local tween = Theme.Tween(menuSound, { Volume = 0 }, Constants.AUDIO.MUSIC_FADE_DURATION)
		tween.Completed:Connect(function()
			if not isMenuOpen and menuSound then
				menuSound:Stop()
			end
		end)
	end
end

--[[
	Scripted cinematic camera drift looping across Workspace.MenuCameraPath waypoints.
	Gracefully falls back to a fixed camera angle if the folder is missing or invalid.
--]]
function MenuController:StartCameraPan()
	if isDrifting then return end
	isDrifting = true

	camera.CameraType = Enum.CameraType.Scriptable

	-- Lock camera to Scriptable while menu is active so Roblox's default character spawn logic cannot override it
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

	local cameraPathFolder = workspace:FindFirstChild(Constants.CAMERA.PATH_FOLDER_NAME) :: Folder?
	if not cameraPathFolder then
		warn(string.format("[MenuController] Workspace.%s not found. Using fixed fallback camera.", Constants.CAMERA.PATH_FOLDER_NAME))
		camera.CFrame = Constants.CAMERA.FALLBACK_CFRAME
		return
	end

	-- Collect and sort waypoints by name (Point1, Point2, Point3...)
	local waypoints: { BasePart } = {}
	for _, child in ipairs(cameraPathFolder:GetChildren()) do
		if child:IsA("BasePart") then
			table.insert(waypoints, child)
		end
	end

	table.sort(waypoints, function(a: BasePart, b: BasePart)
		local numA = tonumber(string.match(a.Name, "%d+")) or 0
		local numB = tonumber(string.match(b.Name, "%d+")) or 0
		return numA < numB
	end)

	if #waypoints < 2 then
		warn("[MenuController] Insufficient waypoints in MenuCameraPath (need at least 2). Using fixed camera.")
		if #waypoints == 1 then
			camera.CFrame = waypoints[1].CFrame
		else
			camera.CFrame = Constants.CAMERA.FALLBACK_CFRAME
		end
		return
	end

	-- Position camera initially at the first waypoint
	camera.CFrame = waypoints[1].CFrame

	-- Recursive looping tween between sorted waypoints
	local currentIndex = 1
	local function driftToNextPoint()
		if not isDrifting then return end

		currentIndex = (currentIndex % #waypoints) + 1
		local targetPoint = waypoints[currentIndex]

		local tweenInfo = TweenInfo.new(
			Constants.CAMERA.DRIFT_WAYPOINT_TIME,
			Enum.EasingStyle.Sine,
			Enum.EasingDirection.InOut
		)

		currentActiveCameraTween = TweenService:Create(camera, tweenInfo, {
			CFrame = targetPoint.CFrame
		})

		currentActiveCameraTween.Completed:Connect(function(playbackState: Enum.PlaybackState)
			if playbackState == Enum.PlaybackState.Completed and isDrifting then
				driftToNextPoint()
			end
		end)

		currentActiveCameraTween:Play()
	end

	driftToNextPoint()
	print("[MenuController] Background camera pan active and drifting.")
end

--[[
	Cancels active camera drift and restores default character camera.
--]]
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

	camera.CameraType = Enum.CameraType.Custom
	local character = player.Character
	if character then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			camera.CameraSubject = humanoid
		end
	end
	print("[MenuController] Restored camera to default player control.")
end

--[[
	Displays the Leave Game confirmation prompt.
--]]
function MenuController:PromptExit()
	if menuGui then
		Dialog.ShowExitConfirm(menuGui)
	end
end

return MenuController
