--!strict
--[[
	ClientLoader.client.luau
	Main client bootstrapper. Runs in StarterPlayerScripts.
	All errors are caught and printed so they are always visible in Output.
--]]

-- FIRST print -- proves this script is running at all
print("[ClientLoader] *** SCRIPT STARTED ***")

local function boot()
	local ReplicatedStorage = game:GetService("ReplicatedStorage")

	print("[ClientLoader] Waiting for Shared folder...")
	local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
	if not Shared then
		error("[ClientLoader] FATAL: ReplicatedStorage.Shared not found after 15s")
	end
	print("[ClientLoader] Shared found.")

	print("[ClientLoader] Waiting for controllers folder...")
	-- script is inside StarterPlayerScripts; sibling folders replicate here too
	local controllers = script.Parent:WaitForChild("controllers", 15)
	if not controllers then
		error("[ClientLoader] FATAL: controllers folder not found after 15s")
	end
	print("[ClientLoader] controllers found: " .. controllers.ClassName)

	local ui = script.Parent:WaitForChild("ui", 15)
	if not ui then
		error("[ClientLoader] FATAL: ui folder not found after 15s")
	end
	print("[ClientLoader] ui found.")

	local MenuController = require(controllers:WaitForChild("MenuController"))
	local ChapterSelectController = require(controllers:WaitForChild("ChapterSelectController"))
	print("[ClientLoader] All modules required successfully.")

	-- Init pass
	local function safeInit(name: string, ctrl: any)
		local ok, err = pcall(function() ctrl:Init() end)
		if not ok then
			warn(string.format("[ClientLoader] ERROR during %s:Init() -> %s", name, tostring(err)))
		else
			print(string.format("[ClientLoader] %s:Init() OK", name))
		end
	end

	-- Start pass
	local function safeStart(name: string, ctrl: any)
		local ok, err = pcall(function() ctrl:Start() end)
		if not ok then
			warn(string.format("[ClientLoader] ERROR during %s:Start() -> %s", name, tostring(err)))
		else
			print(string.format("[ClientLoader] %s:Start() OK", name))
		end
	end

	safeInit("MenuController", MenuController)
	safeInit("ChapterSelectController", ChapterSelectController)

	safeStart("MenuController", MenuController)
	safeStart("ChapterSelectController", ChapterSelectController)

	print("[ClientLoader] *** BOOT COMPLETE ***")
end

-- Wrap the entire boot in xpcall so even require-time errors appear
local ok, err = xpcall(boot, function(e)
	return debug.traceback(e, 2)
end)

if not ok then
	warn("[ClientLoader] *** FATAL BOOT ERROR ***\n" .. tostring(err))
end
