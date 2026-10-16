--!strict
--[[
	ChapterSelectController.luau
	Client-side controller managing the side-scrolling Chapter Select carousel:
	- Populates cards dynamically from Shared/ChapterData
	- Shows unlocked cards with thumbnails, titles, and descriptions
	- Renders locked cards greyed-out with a "?" icon and hidden info
	- Triggers chapter load requests to ServerScriptService
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local ChapterData = require(Shared:WaitForChild("ChapterData"))

type ChapterInfo = Types.ChapterInfo

local ChapterSelectController = {}
ChapterSelectController.__index = ChapterSelectController

local isOpen = false
local isRequestingPlay = false

function ChapterSelectController:Init()
	print("[ChapterSelectController] Initializing...")
	-- UI bindings for ScrollingFrame will be hooked in Phase 3
end

function ChapterSelectController:Start()
	print("[ChapterSelectController] Starting...")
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
	Refreshes and renders all chapter cards based on unlocked player data.
--]]
function ChapterSelectController:RefreshCards()
	local allChapters = ChapterData.GetAllChapters()
	print(string.format("[ChapterSelectController] Rendering %d chapters into carousel.", #allChapters))
	-- Dynamic card generation in ScrollingFrame will be implemented in Phase 3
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

