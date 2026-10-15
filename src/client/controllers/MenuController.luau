--!strict
--[[
	MenuController.luau
	Client-side controller managing the Main Menu interface:
	- Buttons: Start, Options, Credits, Exit (with hover states)
	- Scripted slow-panning camera drifting over a scenic rustic map
	- Background menu music with volume control
	- Options modal (Volume sliders, graphics)
	- Credits modal (SCP attribution and licenses)
	- Exit game confirmation prompt
--]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local MenuController = {}
MenuController.__index = MenuController

local isMenuOpen = false
local cameraRenderConnection: RBXScriptConnection? = nil

function MenuController:Init()
	print("[MenuController] Initializing...")
	-- UI bindings will be wired in Phase 2
end

function MenuController:Start()
	print("[MenuController] Starting...")
	self:OpenMenu()
end

--[[
	Opens the main menu interface and activates background scene camera motion.
--]]
function MenuController:OpenMenu()
	if isMenuOpen then return end
	isMenuOpen = true
	print("[MenuController] Main menu opened.")
	self:StartCameraPan()
end

--[[
	Closes the main menu when transitioning into gameplay.
--]]
function MenuController:CloseMenu()
	if not isMenuOpen then return end
	isMenuOpen = false
	print("[MenuController] Main menu closed.")
	self:StopCameraPan()
end

--[[
	Begins smooth slow camera drift over the rustic backdrop scene.
--]]
function MenuController:StartCameraPan()
	-- Scripted camera path will be implemented in Phase 2
	print("[MenuController] Background camera pan started.")
end

--[[
	Restores default camera behavior when leaving menu.
--]]
function MenuController:StopCameraPan()
	if cameraRenderConnection then
		cameraRenderConnection:Disconnect()
		cameraRenderConnection = nil
	end
	if camera then
		camera.CameraType = Enum.CameraType.Custom
	end
end

--[[
	Prompts the player with a confirmation dialog to exit/leave the game.
--]]
function MenuController:PromptExit()
	print("[MenuController] Prompting player exit confirmation.")
	-- Native Roblox prompt or custom confirmation UI
end

return MenuController
