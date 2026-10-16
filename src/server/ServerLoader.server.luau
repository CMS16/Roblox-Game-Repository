--!strict
--[[
	ServerLoader.server.luau
	Main server bootstrapper executing under ServerScriptService.
	Initializes and starts game services in order.
--]]

local ServerScriptService = game:GetService("ServerScriptService")
local Services = ServerScriptService:WaitForChild("services")

local ChapterService = require(Services:WaitForChild("ChapterService"))
local SaveService = require(Services:WaitForChild("SaveService"))
local ChoiceService = require(Services:WaitForChild("ChoiceService"))

local services = {
	SaveService,
	ChoiceService,
	ChapterService,
}

print("[Server] Bootstrapping SCP Story Game Services...")

-- 1. Initialize all services
for _, service in ipairs(services) do
	if typeof(service.Init) == "function" then
		service:Init()
	end
end

-- 2. Start all services
for _, service in ipairs(services) do
	if typeof(service.Start) == "function" then
		service:Start()
	end
end

print("[Server] All services initialized and started successfully.")

