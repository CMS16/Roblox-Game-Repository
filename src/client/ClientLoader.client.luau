--!strict
--[[
	ClientLoader.client.luau
	Main client bootstrapper executing under StarterPlayerScripts.
	Initializes and starts game controllers in order.
--]]

local StarterPlayerScripts = script.Parent
local Controllers = StarterPlayerScripts:WaitForChild("controllers")

local MenuController = require(Controllers:WaitForChild("MenuController"))
local ChapterSelectController = require(Controllers:WaitForChild("ChapterSelectController"))

local controllers = {
	MenuController,
	ChapterSelectController,
}

print("[Client] Bootstrapping SCP Story Game Controllers...")

-- 1. Initialize all controllers
for _, controller in ipairs(controllers) do
	if typeof(controller.Init) == "function" then
		controller:Init()
	end
end

-- 2. Start all controllers
for _, controller in ipairs(controllers) do
	if typeof(controller.Start) == "function" then
		controller:Start()
	end
end

print("[Client] All controllers initialized and started successfully.")

