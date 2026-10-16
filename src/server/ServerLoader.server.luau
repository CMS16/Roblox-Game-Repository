--!strict
--[[
	ServerLoader.server.luau
	Main server bootstrapper. Runs in ServerScriptService.
	Also disables CharacterAutoLoads so the client menu can decide when to spawn the character.
--]]

print("[ServerLoader] Starting...")

local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")

-- Disable automatic character spawning so the menu plays first.
-- The client (or ChapterService) will manually load the character when gameplay begins.
-- NOTE: This is the key setting that stops the default character from spawning on join.
Players.CharacterAutoLoads = false
print("[ServerLoader] CharacterAutoLoads = false (menu will control spawning).")

local Services = ServerScriptService:WaitForChild("services")

local ChapterService = require(Services:WaitForChild("ChapterService"))
local SaveService = require(Services:WaitForChild("SaveService"))
local ChoiceService = require(Services:WaitForChild("ChoiceService"))

local allServices = { SaveService, ChoiceService, ChapterService }

print("[Server] Bootstrapping SCP Story Game Services...")

for _, service in ipairs(allServices) do
	if typeof(service.Init) == "function" then
		local ok, err = pcall(function() service:Init() end)
		if not ok then warn("[ServerLoader] Init error: " .. tostring(err)) end
	end
end

for _, service in ipairs(allServices) do
	if typeof(service.Start) == "function" then
		local ok, err = pcall(function() service:Start() end)
		if not ok then warn("[ServerLoader] Start error: " .. tostring(err)) end
	end
end

print("[Server] All services started.")
