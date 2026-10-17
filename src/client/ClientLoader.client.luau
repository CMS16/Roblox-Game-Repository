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

	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local player = Players.LocalPlayer

	local MenuController = require(controllers:WaitForChild("MenuController"))
	local ChapterSelectController = require(controllers:WaitForChild("ChapterSelectController"))
	local ObjectiveController = require(controllers:WaitForChild("ObjectiveController"))
	local DialogueController = require(controllers:WaitForChild("DialogueController"))
	print("[ClientLoader] All controller modules required successfully.")

	local bootErrors = 0

	-- Init pass
	local function safeInit(name: string, ctrl: any)
		local ok, err = pcall(function() ctrl:Init() end)
		if not ok then
			bootErrors += 1
			warn(string.format("[ClientLoader] ERROR during %s:Init() -> %s", name, tostring(err)))
		else
			print(string.format("[ClientLoader] %s:Init() OK", name))
		end
	end

	-- Start pass
	local function safeStart(name: string, ctrl: any)
		local ok, err = pcall(function() ctrl:Start() end)
		if not ok then
			bootErrors += 1
			warn(string.format("[ClientLoader] ERROR during %s:Start() -> %s", name, tostring(err)))
		else
			print(string.format("[ClientLoader] %s:Start() OK", name))
		end
	end

	safeInit("MenuController", MenuController)
	safeInit("ChapterSelectController", ChapterSelectController)
	safeInit("ObjectiveController", ObjectiveController)
	safeInit("DialogueController", DialogueController)

	safeStart("MenuController", MenuController)
	safeStart("ChapterSelectController", ChapterSelectController)
	safeStart("ObjectiveController", ObjectiveController)
	safeStart("DialogueController", DialogueController)

	-- Studio diagnostic listener: responds to /testclient ClientPing from server
	if RunService:IsStudio() then
		task.spawn(function()
			local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 15)
			if not remotesFolder then return end

			local pingEvent = remotesFolder:WaitForChild("ClientPing", 15) :: RemoteEvent?
			local pongEvent = remotesFolder:WaitForChild("ClientPong", 15) :: RemoteEvent?

			if pingEvent and pongEvent then
				pingEvent.OnClientEvent:Connect(function()
					local playerGui = player:FindFirstChild("PlayerGui")
					local dialogueGui = playerGui and playerGui:FindFirstChild("DialogueGui") :: ScreenGui?
					local objectiveGui = playerGui and playerGui:FindFirstChild("ObjectiveGui") :: ScreenGui?

					local report = {
						player = {
							name = player.Name,
							userId = player.UserId,
							hasCharacter = (player.Character ~= nil),
							hasHumanoid = (player.Character and player.Character:FindFirstChildOfClass("Humanoid") ~= nil) or false,
						},
						dialogueController = DialogueController:GetStatus(),
						objectiveController = ObjectiveController:GetStatus(),
						gui = {
							dialogueGuiExists = (dialogueGui ~= nil),
							dialogueGuiEnabled = (dialogueGui ~= nil and dialogueGui.Enabled == true),
							dialogueBoxExists = (dialogueGui and dialogueGui:FindFirstChild("DialogueBox") ~= nil) or false,
							objectiveGuiExists = (objectiveGui ~= nil),
							objectiveGuiEnabled = (objectiveGui ~= nil and objectiveGui.Enabled == true),
							objectiveHUDExists = (objectiveGui and objectiveGui:FindFirstChild("ObjectiveHUD") ~= nil) or false,
						},
					}

					pongEvent:FireServer(report)
					print("[ClientLoader] Replied to /testclient ping with status report.")
				end)
				print("[ClientLoader] Studio ClientPing listener hooked.")
			end
		end)
	end

	print(string.format("[ClientLoader] BOOT COMPLETE with %d error(s)", bootErrors))
end

-- Wrap the entire boot in xpcall so even require-time errors appear
local ok, err = xpcall(boot, function(e)
	return debug.traceback(e, 2)
end)

if not ok then
	warn("[ClientLoader] *** FATAL BOOT ERROR ***\n" .. tostring(err))
end
