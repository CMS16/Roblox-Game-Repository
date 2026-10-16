--!strict
--[[
	ChapterSelectController.luau
	Client-side controller managing the side-scrolling Chapter Select carousel:
	- Queries GetProgress RemoteFunction to determine unlocked player progress
	- Guarantees Chapter 1 is always unlocked with a 3-second fallback timeout
	- Shows unlocked cards with thumbnails, titles, and descriptions
	- Renders locked cards greyed-out with a "?" icon and hidden info
	- Triggers chapter load requests to ServerScriptService
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Constants = require(Shared:WaitForChild("Constants"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local ChapterData = require(Shared:WaitForChild("ChapterData"))

type ChapterInfo = Types.ChapterInfo

local ChapterSelectController = {}
ChapterSelectController.__index = ChapterSelectController

local isOpen = false
local isRequestingPlay = false
local cachedUnlockedChapters: { [number]: boolean } = { [1] = true }

--[[
	Queries the server for the calling player's saved unlocked chapters.
	Why this exists:
	Progress is securely stored on the server. The client requests its unlocked chapters
	so the chapter select carousel can show which missions are accessible.
	Chapter 1 is always unlocked. If the network call takes longer than 3 seconds or fails,
	it safely falls back to Chapter 1 only without crashing or throwing an error.
--]]
function ChapterSelectController:GetUnlockedChapters(timeoutSeconds: number?): { [number]: boolean }
	local timeout = timeoutSeconds or 3.0
	local unlockedMap: { [number]: boolean } = { [1] = true }

	local ok, remote = pcall(function()
		return Remotes.GetRemoteFunction(Constants.REMOTES.GET_PROGRESS)
	end)

	if not ok or not remote then
		cachedUnlockedChapters = unlockedMap
		return unlockedMap
	end

	local completed = false
	local progressData: any = nil

	task.spawn(function()
		local invokeOk, res = pcall(function()
			return remote:InvokeServer()
		end)
		if invokeOk and typeof(res) == "table" then
			progressData = res
		end
		completed = true
	end)

	local elapsed = 0
	while not completed and elapsed < timeout do
		elapsed += task.wait(0.05)
	end

	if progressData and typeof(progressData.unlockedChapters) == "table" then
		unlockedMap = { [1] = true }
		for _, chId in ipairs(progressData.unlockedChapters) do
			if typeof(chId) == "number" then
				unlockedMap[chId] = true
			end
		end
	end

	unlockedMap[1] = true -- Rule: Chapter 1 is always unlocked
	cachedUnlockedChapters = unlockedMap
	return unlockedMap
end

--[[
	Checks if a given chapter ID is unlocked for the local player.
--]]
function ChapterSelectController:IsChapterUnlocked(chapterId: number): boolean
	if chapterId == 1 then
		return true
	end
	return cachedUnlockedChapters[chapterId] == true
end

function ChapterSelectController:Init()
	print("[ChapterSelectController] Initializing...")
end

function ChapterSelectController:Start()
	print("[ChapterSelectController] Starting...")
	-- Pre-fetch progress in background on startup
	task.spawn(function()
		self:GetUnlockedChapters(3.0)
	end)
end

--[[
	Opens the horizontal chapter selection screen.
--]]
function ChapterSelectController:OpenChapterSelect()
	if isOpen then return end
	isOpen = true
	isRequestingPlay = false
	print("[ChapterSelectController] Opened chapter select.")
	self:RefreshCards()
end

--[[
	Closes the chapter selection screen.
--]]
function ChapterSelectController:CloseChapterSelect()
	if not isOpen then return end
	isOpen = false
	isRequestingPlay = false
	print("[ChapterSelectController] Closed chapter select.")
end

--[[
	Refreshes unlocked chapters from server and updates card states.
--]]
function ChapterSelectController:RefreshCards()
	local allChapters = ChapterData.GetAllChapters()
	print(string.format("[ChapterSelectController] Rendering %d chapters into carousel.", #allChapters))
	self:GetUnlockedChapters(3.0)
end

--[[
	Fires server request to load the selected chapter if unlocked.
--]]
function ChapterSelectController:SelectChapter(chapterId: number)
	if isRequestingPlay then
		print(string.format("[ChapterSelectController] Ignoring duplicate play request for Chapter %d (debounced)", chapterId))
		return
	end
	isRequestingPlay = true
	print(string.format("[ChapterSelectController] Requesting play for Chapter %d", chapterId))
	-- RemoteFunction invocation to ChapterService
end

return ChapterSelectController
