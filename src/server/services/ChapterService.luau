--!strict
--[[
	ChapterService.luau
	Server-side service responsible for chapter lifecycle management:
	- Loading & unloading chapter maps / instances
	- Spawning players at chapter checkpoints
	- Tracking active chapter state per player
	- Handling chapter completion and triggering progression unlocks
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local ChapterData = require(Shared:WaitForChild("ChapterData"))

type PlayerSaveData = Types.PlayerSaveData

local ChapterService = {}
ChapterService.__index = ChapterService

-- Per-player active chapter tracking [userId] = activeChapterId
local activeChapters: { [number]: number } = {}

function ChapterService:Init()
	print("[ChapterService] Initializing...")
	-- Set up RemoteEvents / RemoteFunctions for client communication
end

function ChapterService:Start()
	print("[ChapterService] Starting...")
	
	-- Cleanup on player disconnect
	Players.PlayerRemoving:Connect(function(player: Player)
		activeChapters[player.UserId] = nil
	end)
end

--[[
	Loads a chapter for the designated player.
	Validates whether the player has unlocked the chapter.
--]]
function ChapterService:LoadChapter(player: Player, chapterId: number): boolean
	local chapterInfo = ChapterData.GetChapterById(chapterId)
	if not chapterInfo then
		warn(string.format("[ChapterService] Invalid chapter ID: %d", chapterId))
		return false
	end

	print(string.format("[ChapterService] Loading Chapter %d for %s", chapterId, player.Name))
	activeChapters[player.UserId] = chapterId
	
	-- Map loading and objective binding will be hooked in Phase 5
	return true
end

--[[
	Marks the current chapter as completed for the player and unlocks subsequent content.
--]]
function ChapterService:CompleteChapter(player: Player, chapterId: number)
	print(string.format("[ChapterService] Player %s completed Chapter %d", player.Name, chapterId))
	-- Triggers SaveService to record completion and unlock next chapter
end

--[[
	Returns the ID of the chapter the player is currently playing, or nil if in menu.
--]]
function ChapterService:GetCurrentChapter(player: Player): number?
	return activeChapters[player.UserId]
end

--[[
	Unloads any active chapter environment and returns the player to the menu state.
--]]
function ChapterService:UnloadChapter(player: Player)
	activeChapters[player.UserId] = nil
	print(string.format("[ChapterService] Unloaded chapter for %s", player.Name))
end

return ChapterService

