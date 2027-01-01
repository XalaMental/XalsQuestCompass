-- Xal's Quest Compass
-- Shows a toggleable window listing every quest in your log that is
-- complete and ready to turn in, styled to sit comfortably next to the
-- native Blizzard Objective Tracker. Includes live distances and
-- one-click navigation using WoW's built-in SuperTrack arrow.

local ADDON_NAME = ...

-- Shared global table so MinimapButton.lua (LibDataBroker/LibDBIcon-based,
-- same pattern as Routes/Courier) can call back into this file without a
-- full addonTable restructure - same simple-global-table approach Craft
-- Courier already uses (XC = XC or {}).
XQC = XQC or {}

-------------------------------------------------
-- Colors
-------------------------------------------------
local GOLD = { 1, 0.82, 0 }
local MOCKUP_GREEN = { 0.11, 0.56, 0.31 } -- darkened from #2ecc71 (2026-09-02, still too light) - GREEN above is brighter/lighter, wrong for this row
local ZONE_BLUE = { 0.00, 0.44, 0.87 } -- #0070DD, Blizzard's standard shaman class color

-------------------------------------------------
-- Compat (Retail vs Classic)
-------------------------------------------------
-- MoP Classic and Classic Era share one codebase under the hood (confirmed by
-- diffing the client UI trees - only ~80 files differ out of ~3000), so
-- "Classic" below covers both flavors at once; there's no need to tell them
-- apart any further than this.
--
-- Retail's C_QuestLog has 90 members; Classic has 11 - quest-log traversal,
-- distance, and waypoint functions are simply absent there, replaced by older
-- plain-global functions with different shapes (index-based instead of
-- questID-based in a couple of spots). C_QuestLog.GetInfo is retail-only in
-- every form and never present on Classic, so it doubles as a one-time flavor
-- check.
local IS_CLASSIC = C_QuestLog.GetInfo == nil

-- WoW Forever has the modern quest-log functions (so IS_CLASSIC is false) but not the retail distance/waypoint ones.
local USE_MAP_LOCATION = IS_CLASSIC or not (C_QuestLog.GetDistanceSqToQuest and C_QuestLog.GetNextWaypoint and C_QuestLog.GetNextWaypointForMap)

-- Returns questID, title, isHeader, isHidden for quest-log entry `index`
-- (1-based), or nil if there's nothing there. isHidden covers entries the
-- game itself keeps out of the player's visible quest log (e.g. Renown
-- reward-track notifications) but that still show up in raw traversal -
-- callers must skip these or things that were never real quests show up
-- as if they were.
local function Compat_GetQuestEntry(index)
	if IS_CLASSIC then
		-- GetQuestLogTitle returns positionally, not as a table; questID is
		-- return #8, isHidden is return #16 (verified against live Classic
		-- source, both flavors).
		local title, _, _, isHeader, _, _, _, questID, _, _, _, _, _, _, _, isHidden = GetQuestLogTitle(index)
		if not title then return nil end
		return questID, title, isHeader, isHidden
	end
	local info = C_QuestLog.GetInfo(index)
	if not info then return nil end
	return info.questID, info.title, info.isHeader, info.isHidden, info.frequency
end

local function Compat_GetNumEntries()
	if IS_CLASSIC then
		return (GetNumQuestLogEntries())
	end
	return C_QuestLog.GetNumQuestLogEntries()
end

local function Compat_IsComplete(questID)
	if IS_CLASSIC then
		return IsQuestComplete(questID) and true or false
	end
	local ok, isComplete = pcall(C_QuestLog.IsComplete, questID)
	return ok and isComplete and true or false
end

-- Classic has no cross-zone distance/waypoint API at all (GetDistanceSqToQuest,
-- GetNextWaypoint and friends don't exist there) - the closest equivalent is
-- C_QuestLog.GetQuestsOnMap(uiMapID), which only reports quests whose turn-in
-- is ON that specific map. So on Classic, location data is only ever available
-- for quests in the player's CURRENT zone; anything elsewhere gets no location
-- data (same bucket retail already uses for off-continent quests). Navigate
-- still works regardless of zone though, via the SuperTrack-equivalent arrow
-- (Compat_SetSuperTracked below), which only needs a questID, not coordinates.
local function Compat_GetQuestMapXY(questID, uiMapID)
	if not uiMapID then return nil end
	local pois = C_QuestLog.GetQuestsOnMap(uiMapID)
	if not pois then return nil end
	for _, poi in ipairs(pois) do
		if poi.questID == questID and poi.x and poi.y then
			return poi.x, poi.y
		end
	end
	return nil
end

-- Track/watch functions take a questID on retail but a quest-LOG-INDEX on
-- Classic - GetQuestLogIndexByID converts between the two.
local function Compat_GetQuestWatchType(questID)
	if IS_CLASSIC then
		local index = GetQuestLogIndexByID(questID)
		return index and index > 0 and IsQuestWatched(index)
	end
	return C_QuestLog.GetQuestWatchType(questID)
end

local function Compat_AddQuestWatch(questID)
	if IS_CLASSIC then
		local index = GetQuestLogIndexByID(questID)
		if index and index > 0 then AddQuestWatch(index) end
		return
	end
	C_QuestLog.AddQuestWatch(questID)
end

local function Compat_RemoveQuestWatch(questID)
	if IS_CLASSIC then
		local index = GetQuestLogIndexByID(questID)
		if index and index > 0 then RemoveQuestWatch(index) end
		return
	end
	C_QuestLog.RemoveQuestWatch(questID)
end

-- Points WoW's own on-screen tracking arrow at a quest, or clears it (pass
-- nil/false). C_SuperTrack doesn't exist on Classic at all; the equivalent
-- there is a couple of plain globals. 0 is the real API's own "none" value -
-- passing nil straight through was throwing ("Usage: number expected"),
-- confirmed 2026-09-02 via debug output: StopNavigating() silently died on
-- this exact call, which is why clicking Navigate a second time never
-- turned it off. pcall as a second line of defense so a future API quirk
-- here can never again silently break the toggle.
local function Compat_SetSuperTracked(questID)
	local clearedID = questID or 0
	if IS_CLASSIC then
		if SetSuperTrackedQuestID then pcall(SetSuperTrackedQuestID, clearedID) end
		return
	end
	if C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then
		pcall(C_SuperTrack.SetSuperTrackedQuestID, clearedID)
	end
end

-------------------------------------------------
-- Fonts
-------------------------------------------------
-- Stock font files that ship with every WoW client (no extra files
-- needed). "Custom" points at Fonts/CustomFont.ttf inside this addon's
-- own folder -- drop a .ttf you own there with that exact name and pick
-- "Custom" from the dropdown to use it.
local FONT_OPTIONS = {
	{ key = "FRIZQT", name = "Friz Quadrata (default)", path = "Fonts\\FRIZQT__.TTF" },
	{ key = "ARIALN", name = "Arial Narrow", path = "Fonts\\ARIALN.TTF" },
	{ key = "SKURRI", name = "Skurri", path = "Fonts\\SKURRI.TTF" },
	{ key = "MORPHEUS", name = "Morpheus", path = "Fonts\\MORPHEUS.TTF" },
	{ key = "CUSTOM", name = "Simply Sans Bold", path = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Fonts\\CustomFont.ttf" },
	{ key = "FIRASANS", name = "Fira Sans Medium", path = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Fonts\\FiraSans-Medium.ttf" },
	{ key = "CINZEL", name = "Cinzel Bold", path = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Fonts\\Cinzel-Bold.ttf" },
	{ key = "INTER", name = "Inter Regular", path = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Fonts\\Inter-Regular.ttf" },
}

local OUTLINE_OPTIONS = {
	{ key = "NONE", name = "None", flag = "" },
	{ key = "OUTLINE", name = "Outline", flag = "OUTLINE" },
	{ key = "THICKOUTLINE", name = "Thick Outline", flag = "THICKOUTLINE" },
}

local function GetFontOption(key)
	for _, opt in ipairs(FONT_OPTIONS) do
		if opt.key == key then return opt end
	end
	return FONT_OPTIONS[1]
end

local function GetOutlineOption(key)
	for _, opt in ipairs(OUTLINE_OPTIONS) do
		if opt.key == key then return opt end
	end
	return OUTLINE_OPTIONS[1]
end

local function GetPlayerClassColor()
	local classFile = select(2, UnitClass("player"))
	local c = C_ClassColor and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(classFile)
	if c then return c.r, c.g, c.b end
	return GOLD[1], GOLD[2], GOLD[3]
end

-------------------------------------------------
-- Saved variables / defaults
-------------------------------------------------
local defaults = {
	point = { "CENTER", "CENTER", 0, 100 },
	width = 370,
	height = 420,
	autoShow = true,
	autoNavigateNearest = false,
	currentZoneOnly = false,
	fontKey = "CUSTOM",
	fontSize = 13,
	outlineKey = "OUTLINE",
	fontShadow = true,
	shadowColor = { 0, 0, 0 },
	useClassColor = false,
	customFontColor = { 1, 0.82, 0 },
	elvuiSkinning = false,
	fadeWhenEmpty = true,
	iconPos = { x = -300, y = 250 },
	iconSize = 64,
	windowScale = 0.7,
	autoTurnIn = false,
	autoAccept = false,
	readySound = false,
	skin = "ember", -- the colors every window uses (XalsSkins.lua)
	style = "bubble", -- the shape of every window: bubble, stone or scroll (XalsStyles.lua)
	useTomTom = true, -- Navigate goes to TomTom when it's installed
	compassArrow = true, -- our own arrow (Arrow.lua), needs Shortest Path Forever
	pathStyle = "line", -- how the walk is drawn on the maps: "line" or "dots"
}

local function InitDB()
	XalsQuestCompassDB = XalsQuestCompassDB or {}
	for k, v in pairs(defaults) do
		if XalsQuestCompassDB[k] == nil then
			XalsQuestCompassDB[k] = v
		end
	end
	-- Applied here, before any window is built, so everything picks it up.
	XalsQuestCompassDB.skin = XQC.BrandStyle.ApplySkin(XalsQuestCompassDB.skin)
	XalsQuestCompassDB.style = XQC.BrandStyle.ApplyStyle(XalsQuestCompassDB.style)
end

-------------------------------------------------
-- State
-------------------------------------------------
local QTT -- main frame
local optionsPanel
local CreateMainFrame, CreateCompactIcon -- forward-declared; XQC.ApplySkinLive rebuilds both
local lastReadyCount = 0
local currentNavQuestID = nil -- which quest we're currently pointing the player toward
local currentDisplayIndex = 1 -- which ready quest (1 = closest) is currently shown in the single-quest display
local UpdateRouteFooter -- forward-declared; assigned in the Route planning section, called from RefreshList
local RefreshList -- forward-declared; assigned below, called from XQC.ToggleMinimized (defined earlier in the file)

-------------------------------------------------
-- Custom font objects
-------------------------------------------------
-- Every quest row (and the window header) draws from these two shared
-- font objects, so changing a setting updates everything at once.
local titleFontObj = CreateFont("XalsQuestCompassTitleFont")
local smallFontObj = CreateFont("XalsQuestCompassSmallFont")
-- Seed both with a guaranteed-valid stock font immediately, so any
-- FontString that uses them before ApplyFontSettings() runs (or if a
-- custom font ever fails to load) never hits a "Font not set" error.
titleFontObj:SetFont("Fonts\\FRIZQT__.TTF", 15, "OUTLINE")
smallFontObj:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")

-- Quest row title font - fixed, not tied to the font picker above. The
-- confirmed mockup's row name is literally set in Inter, weight 600 - so
-- this is the real Inter SemiBold static TTF (rsms/inter v3.19), not a
-- substitute already used elsewhere in the addon.
local rowNameFontObj = CreateFont("XalsQuestCompassRowNameFont")
rowNameFontObj:SetFont("Interface\\AddOns\\" .. ADDON_NAME .. "\\Fonts\\Inter-SemiBold.ttf", 14, "")
rowNameFontObj:SetShadowOffset(1, -1)
rowNameFontObj:SetShadowColor(0, 0, 0, 1)

-- Body text (row distance/tag, header count) - the mockup's regular-weight
-- Inter, no shadow at all (the row's own dark background handles contrast,
-- confirmed 2026-09-02 - a text shadow on top of it read as an unwanted
-- extra outline).
local rowBodyFontObj = CreateFont("XalsQuestCompassRowBodyFont")
rowBodyFontObj:SetFont("Interface\\AddOns\\" .. ADDON_NAME .. "\\Fonts\\Inter-Regular.ttf", 12, "")


local function ApplyFontSettings()
	local opt = GetFontOption(XalsQuestCompassDB.fontKey)
	local outline = GetOutlineOption(XalsQuestCompassDB.outlineKey)
	local size = XalsQuestCompassDB.fontSize or 13

	local ok = pcall(function()
		titleFontObj:SetFont(opt.path, size + 2, outline.flag)
		smallFontObj:SetFont(opt.path, math.max(8, size - 3), outline.flag)
	end)
	if not ok then
		-- Fall back to the default stock font if a custom/missing file was picked
		titleFontObj:SetFont(FONT_OPTIONS[1].path, size + 2, outline.flag)
		smallFontObj:SetFont(FONT_OPTIONS[1].path, math.max(8, size - 3), outline.flag)
	end

	local sc = XalsQuestCompassDB.shadowColor or { 0, 0, 0 }
	titleFontObj:SetShadowOffset(XalsQuestCompassDB.fontShadow and 1 or 0, XalsQuestCompassDB.fontShadow and -1 or 0)
	titleFontObj:SetShadowColor(sc[1], sc[2], sc[3], XalsQuestCompassDB.fontShadow and 1 or 0)
	smallFontObj:SetShadowOffset(XalsQuestCompassDB.fontShadow and 1 or 0, XalsQuestCompassDB.fontShadow and -1 or 0)
	smallFontObj:SetShadowColor(sc[1], sc[2], sc[3], XalsQuestCompassDB.fontShadow and 1 or 0)

	if QTT then
		QTT:SetScale(XalsQuestCompassDB.windowScale or 1.0)
	end
end

local function GetDefaultTitleColor()
	if XalsQuestCompassDB.useClassColor then
		return GetPlayerClassColor()
	end
	local c = XalsQuestCompassDB.customFontColor or GOLD
	-- The untouched default (gold) follows the skin's text color, so titles stay
	-- readable on the light skin; any color the player picks is used as is.
	if c[1] == 1 and c[2] == 0.82 and c[3] == 0 then
		local body = XQC.BrandStyle.BODY_COLOR
		return body[1], body[2], body[3]
	end
	return c[1], c[2], c[3]
end

-------------------------------------------------
-- Small UI helpers
-------------------------------------------------

-- A rounded bar divider (Xals3D); the caller sets its own anchors and width.
local function CreateDivider(parent)
	return XQC.BrandStyle.DrawDivider(parent, 0, 0, 1)
end

-- A color this file draws for itself, from the current skin by the same rules
-- Xals3D.lua uses, so every skin gets it.

-- A raised card's fill: a shade apart from the surface it sits on.
local function CardColor()
	local Brand = XQC.BrandStyle
	local w, p = Brand.BG, Brand.PANEL_COLOR
	if math.abs(w[1] - p[1]) + math.abs(w[2] - p[2]) + math.abs(w[3] - p[3]) < 0.01 then
		return w[1] + (1 - w[1]) * 0.07, w[2] + (1 - w[2]) * 0.07, w[3] + (1 - w[3]) * 0.07, 1
	end
	local to, t = 0, 0.08
	if Brand.IS_LIGHT then to, t = 1, 0.12 end
	return p[1] + (to - p[1]) * t, p[2] + (to - p[2]) * t, p[3] + (to - p[3]) * t, 1
end

-- Xals3D.lua replaces Brand.MakeButton; this keeps the optional ElvUI Skinning
-- setting working for buttons on top of it.
do
	local Brand = XQC.BrandStyle
	local Make3DButton = Brand.MakeButton
	function Brand.MakeButton(parent, text, w, h, onClick)
		local S = Brand.GetElvUISkins()
		if S then return Brand.MakeButtonElvUI(S, parent, text, w, h, onClick) end
		return Make3DButton(parent, text, w, h, onClick)
	end
end
-------------------------------------------------
-- Helpers
-------------------------------------------------

local function FormatDistance(info)
	if USE_MAP_LOCATION then
		-- No real yard distance available on Classic (see Compat_GetQuestMapXY) -
		-- "nearby" is honest about what we actually know: same zone, sorted
		-- nearest-first among same-zone quests, but not a precise number.
		if info.ttt_distSq and info.ttt_onContinent then
			return string.format("%.0f yd away", math.sqrt(info.ttt_distSq))
		elseif info.ttt_distSq ~= nil then
			return "far away"
		end
		if info.ttt_classicSameZone then return "nearby" end
		return ""
	end
	if info.ttt_distSq and info.ttt_onContinent then
		local yards = math.sqrt(info.ttt_distSq)
		return string.format("%.0f yd away", yards)
	elseif info.ttt_distSq ~= nil and not info.ttt_onContinent then
		return "far away"
	end
	-- No distance data at all (some quests, e.g. campaign/story quests,
	-- don't expose one) - "Nearby" beats leaving the line blank.
	return "Nearby"
end

-- Appends "what you'll get" lines to a tooltip for a quest sitting in the log,
-- using the quest-log reward query functions (these work by questID alone --
-- no need to actually be at the quest-giver). GetQuestLogRewardXP is pcall'd
-- since it's known to have been pulled from at least one WoW version in the
-- past (Classic) with no official replacement -- if it's ever unavailable here
-- too, XP just quietly drops off the tooltip instead of breaking it.
-- Lists each reward choice with what it sells for at a vendor and marks the
-- best one. Every lookup is pcall-guarded: a price the game hasn't loaded yet
-- just leaves that line without a price, and if nothing can be read at all the
-- plain "Choose one of N rewards" line stands on its own.
local function AddChoicePriceLines(tooltip, questID, numChoices)
	local coinText = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
	local rows, bestPrice, pricedCount = {}, 0, 0
	for i = 1, numChoices do
		local ok, name, texture, count = pcall(GetQuestLogChoiceInfo, i, questID)
		if ok and name then
			local price
			if GetQuestLogItemLink and GetItemInfo then
				local linkOk, link = pcall(GetQuestLogItemLink, "choice", i, questID)
				if linkOk and link then
					local infoOk, _, _, _, _, _, _, _, _, _, _, sellPrice = pcall(GetItemInfo, link)
					if infoOk and sellPrice then
						price = sellPrice * ((count and count > 0) and count or 1)
						pricedCount = pricedCount + 1
						if price > bestPrice then bestPrice = price end
					end
				end
			end
			rows[#rows + 1] = { name = name, texture = texture, price = price }
		end
	end
	if pricedCount == 0 then return end

	local bestCount = 0
	for _, row in ipairs(rows) do
		if row.price and row.price == bestPrice then bestCount = bestCount + 1 end
	end
	for _, row in ipairs(rows) do
		local icon = row.texture and ("|T" .. row.texture .. ":16|t ") or ""
		local best = bestPrice > 0 and bestCount == 1 and row.price == bestPrice
		local priceText = row.price and (row.price > 0 and coinText(row.price) or "no sell value") or "price unknown"
		local line = icon .. row.name .. "  -  " .. priceText
		if best then
			tooltip:AddLine(line .. "  |cff66ff66(best)|r", 1, 1, 1)
		else
			tooltip:AddLine(line, 0.8, 0.8, 0.8)
		end
	end
end

local function AddRewardPreviewLines(tooltip, questID)
	local addedAny = false

	local money = GetQuestLogRewardMoney(questID)
	if money and money > 0 then
		local coinText = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
		tooltip:AddLine(coinText(money), 1, 0.82, 0)
		addedAny = true
	end

	local xpOk, xp = pcall(GetQuestLogRewardXP, questID)
	if xpOk and xp and xp > 0 then
		tooltip:AddLine(string.format("%d XP", xp), 0.6, 0.6, 1)
		addedAny = true
	end

	local numRewards = GetNumQuestLogRewards(questID) or 0
	for i = 1, numRewards do
		local itemName, itemTexture, numItems = GetQuestLogRewardInfo(i, questID)
		if itemName then
			local icon = itemTexture and ("|T" .. itemTexture .. ":16|t ") or ""
			tooltip:AddLine(icon .. (numItems and numItems > 1 and (itemName .. " x" .. numItems) or itemName), 1, 1, 1)
			addedAny = true
		end
	end

	local numChoices = GetNumQuestLogChoices(questID) or 0
	if numChoices > 1 then
		tooltip:AddLine(string.format("Choose one of %d rewards", numChoices), 0.9, 0.9, 0.4)
		addedAny = true
		AddChoicePriceLines(tooltip, questID, numChoices)
	elseif numChoices == 1 then
		local itemName, itemTexture = GetQuestLogChoiceInfo(1, questID)
		if itemName then
			local icon = itemTexture and ("|T" .. itemTexture .. ":16|t ") or ""
			tooltip:AddLine(icon .. itemName, 1, 1, 1)
			addedAny = true
		end
	end

	if addedAny then
		tooltip:AddLine(" ")
	end
end

-- What handing in every quest in the list is worth, for the line under the
-- card: "5 ready: 12,400 XP, 1g 20s - enough to level up!". XP is left off at
-- max level. nil when there is nothing to total.
function XQC.ReadyWorthText(quests)
	if #quests == 0 then return nil end

	local maxed = GetMaxPlayerLevel and UnitLevel("player") >= GetMaxPlayerLevel()
	local totalXP, totalMoney = 0, 0
	for _, info in ipairs(quests) do
		if not maxed then
			local ok, xp = pcall(GetQuestLogRewardXP, info.questID)
			if ok and xp then totalXP = totalXP + xp end
		end
		totalMoney = totalMoney + (GetQuestLogRewardMoney(info.questID) or 0)
	end

	local parts = {}
	if totalXP > 0 then
		local shown = BreakUpLargeNumbers and BreakUpLargeNumbers(totalXP) or totalXP
		parts[#parts + 1] = string.format("%s XP", shown)
	end
	if totalMoney > 0 then
		local coinText = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
		parts[#parts + 1] = coinText(totalMoney)
	end
	if #parts == 0 then return nil end

	local text = string.format("%d ready: %s", #quests, table.concat(parts, ", "))
	if XQC.ReadyLevelsUp(quests) then
		text = text .. "\n|cff66ff66Enough to level up!|r"
	end
	return text
end

-- True when handing in every quest in the list would level the player up.
-- Always false at max level.
function XQC.ReadyLevelsUp(quests)
	if #quests == 0 then return false end
	if GetMaxPlayerLevel and UnitLevel("player") >= GetMaxPlayerLevel() then return false end
	local totalXP = 0
	for _, info in ipairs(quests) do
		local ok, xp = pcall(GetQuestLogRewardXP, info.questID)
		if ok and xp then totalXP = totalXP + xp end
	end
	local xpMax = UnitXPMax("player")
	return totalXP > 0 and xpMax > 0 and totalXP >= xpMax - UnitXP("player")
end

-- WoW Forever only: with no retail distance API there, a ready quest's turn-in
-- spot is remembered (XalsQuestCompassDB.questSpots) whenever the player is in
-- the zone it's on, so distance, sorting, Navigate and Route All keep working
-- after the player leaves that zone. Forgotten when the quest leaves the log.
-- Every call here is pcall-guarded by its caller: any failure just falls back
-- to the plain current-zone behavior.
local IS_FOREVER = WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT

local function ForeverWorldPoint(uiMapID, x, y)
	local continentID, worldPos = C_Map.GetWorldPosFromMapPos(uiMapID, CreateVector2D(x, y))
	if not continentID or not worldPos then return nil end
	local wx, wy = worldPos:GetXY()
	if not wx then return nil end
	return continentID, wx, wy
end

local function ForeverPlayerWorldPoint()
	local uiMapID = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	if not uiMapID then return nil end
	local pos = C_Map.GetPlayerMapPosition(uiMapID, "player")
	if not pos then return nil end
	local px, py = pos:GetXY()
	if not px then return nil end
	return ForeverWorldPoint(uiMapID, px, py)
end

local function ForeverSpots()
	local spots = XalsQuestCompassDB.questSpots
	if not spots then
		spots = {}
		XalsQuestCompassDB.questSpots = spots
	end
	return spots
end

-- Remembers the spot if the quest is on the player's current map, then sets
-- info's distance fields from the remembered spot (retail's field names, so
-- FormatDistance and the sort need no special case).
local function ForeverApplyDistance(info, questID, playerMapID, x, y)
	local spots = ForeverSpots()
	if x and y then
		local continentID, wx, wy = ForeverWorldPoint(playerMapID, x, y)
		if continentID then
			spots[questID] = { m = playerMapID, mx = x, my = y, c = continentID, x = wx, y = wy }
		end
	end
	local spot = spots[questID]
	if not spot then return end
	local pc, px, py = ForeverPlayerWorldPoint()
	if not pc then return end
	if pc == spot.c then
		local dx, dy = spot.x - px, spot.y - py
		info.ttt_distSq = dx * dx + dy * dy
		info.ttt_onContinent = true
	else
		info.ttt_distSq = 1
		info.ttt_onContinent = false
	end
end

-- The quest's pin on one map, if that map has it.
local function QuestPinOn(questID, uiMapID)
	if not (uiMapID and uiMapID > 0 and C_QuestLog.GetQuestsOnMap) then return nil end
	local x, y = Compat_GetQuestMapXY(questID, uiMapID)
	if not x or (x == 0 and y == 0) then return nil end
	return uiMapID, x, y
end

-- Gets the map and normalized (0-1) coordinates of a quest's turn-in, for
-- TomTom, the compass arrow and Route All. The game answers in different ways
-- depending on the client and where the quest is, so each is tried in turn:
-- its next waypoint (usually empty for a turn-in in your own zone), the
-- quest's pin on your map, its pin on the quest's own map, and on clients
-- without the distance API, the spot remembered from an earlier visit.
local function GetQuestWaypointCoords(questID)
	if not USE_MAP_LOCATION then
		local ok, uiMapID = pcall(C_QuestLog.GetNextWaypoint, questID)
		if ok and uiMapID then
			local ok2, x, y = pcall(C_QuestLog.GetNextWaypointForMap, questID, uiMapID)
			if ok2 and x and y then return uiMapID, x, y end
		end
	end

	local m, x, y = QuestPinOn(questID, C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"))
	if m then return m, x, y end

	if GetQuestUiMapID then
		local ok, ownMap = pcall(GetQuestUiMapID, questID)
		if ok then
			m, x, y = QuestPinOn(questID, ownMap)
			if m then return m, x, y end
		end
	end

	local spot = IS_FOREVER and XalsQuestCompassDB.questSpots and XalsQuestCompassDB.questSpots[questID]
	if spot then return spot.m, spot.mx, spot.my end
	return nil
end

-- If TomTom is installed, this fires its actual /way chat command
-- (via the same handler the game calls when you type it yourself --
-- no direct use of TomTom's Lua API) so TomTom's own arrow/waypoint UI
-- takes over, since that's generally the better navigation experience.
-- Returns true if a TomTom waypoint was sent.
local function SendTomTomWaypoint(questID, title)
	if not (SlashCmdList and SlashCmdList["TOMTOM_WAY"]) then
		print("|cff33ff99Xal's Quest Compass (debug):|r TomTom's /way command isn't registered - SlashCmdList[\"TOMTOM_WAY\"] is nil.")
		return false
	end
	local uiMapID, x, y = GetQuestWaypointCoords(questID)
	if not uiMapID then
		print("|cff33ff99Xal's Quest Compass (debug):|r GetQuestWaypointCoords found no waypoint for this quest (questID " .. tostring(questID) .. ") - falling back to the built-in arrow.")
		return false
	end
	local command = string.format("#%d %.1f %.1f %s", uiMapID, x * 100, y * 100, title or "Quest")
	print("|cff33ff99Xal's Quest Compass (debug):|r Sending to TomTom: " .. command)
	SlashCmdList["TOMTOM_WAY"](command)
	return true
end

-- Whether the game's own tracking was pointed by us, so only ours is cleared.
local usingGameMarker = false

local function ClearGameMarker()
	if usingGameMarker then
		usingGameMarker = false
		Compat_SetSuperTracked(nil)
	end
end

-- Says in chat why the arrow couldn't start, when Shortest Path is installed.
local function StartCompassArrow(questID, title)
	if not XalsQuestCompassDB.compassArrow then return false end
	local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("ShortestPathForever")
	if not (loaded or XQC.Arrow.Available()) then return false end
	local started, why = false, "no location is known for this quest"
	local uiMapID, x, y = GetQuestWaypointCoords(questID)
	if uiMapID then
		started, why = XQC.Arrow.Start(questID, uiMapID, x, y, title or "Quest")
	end
	if not started then
		print("|cff33ff99Xal's Quest Compass:|r The compass arrow couldn't start: " .. why .. ".")
	end
	return started
end

-- Points the player toward the given quest's turn-in: TomTom's waypoint when
-- that setting is on and TomTom is installed, else our compass arrow (it needs
-- Shortest Path Forever), else WoW's built-in tracking arrow.
local function NavigateToQuest(questID, title)
	if not questID then return end

	ClearGameMarker()
	local usedTomTom = XalsQuestCompassDB.useTomTom and SendTomTomWaypoint(questID, title)
	local usedArrow = not usedTomTom and StartCompassArrow(questID, title)
	if not usedArrow then XQC.Arrow.Stop() end
	if not (usedTomTom or usedArrow) then
		Compat_SetSuperTracked(questID)
		usingGameMarker = true
	end
	currentNavQuestID = questID

	if usedTomTom then
		print(string.format("|cff33ff99Xal's Quest Compass:|r Sent a TomTom waypoint for |cffffff00%s|r.", title or "quest"))
	elseif usedArrow then
		print(string.format("|cff33ff99Xal's Quest Compass:|r Navigating to |cffffff00%s|r.", title or "quest"))
	else
		print(string.format("|cff33ff99Xal's Quest Compass:|r Navigating to |cffffff00%s|r. Look for the arrow next to your minimap.", title or "quest"))
	end
end

-- Clicking Navigate a second time on the quest already being navigated to
-- turns it off instead of just re-sending the same waypoint/SuperTrack call.
local function StopNavigating()
	XQC.Arrow.Stop()
	ClearGameMarker()
	currentNavQuestID = nil
end

-------------------------------------------------
-- Data
-------------------------------------------------

-- True when a quest belongs to the zone the player is in, for "This zone
-- only". The quest log files many quests under a part of a zone (Coldridge
-- Valley and Anvilmar are both in Dun Morogh), so any one of these counts:
-- its heading is the zone or the part the player is standing in, it has a pin
-- on the player's map (or the zone map above a smaller one), or its waypoint or
-- own map is the player's.
local function QuestIsInThisZone(questID, header, playerMapID, playerZoneName)
	if header then
		local part = GetSubZoneText and GetSubZoneText()
		if header == playerZoneName or (part ~= "" and header == part) then return true end
	end

	if C_QuestLog.GetQuestsOnMap then
		if Compat_GetQuestMapXY(questID, playerMapID) then return true end
		local map = C_Map.GetMapInfo(playerMapID)
		local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone
		if map and zoneType and map.mapType > zoneType and Compat_GetQuestMapXY(questID, map.parentMapID) then
			return true
		end
	end

	if C_QuestLog.GetNextWaypoint then
		local ok, waypointMapID = pcall(C_QuestLog.GetNextWaypoint, questID)
		if ok and waypointMapID == playerMapID then return true end
	end
	if GetQuestUiMapID then
		local ok, ownMapID = pcall(GetQuestUiMapID, questID)
		if ok and ownMapID == playerMapID then return true end
	end
	return false
end

-- Returns a sorted list (nearest first) of quest-info tables for every
-- quest in the quest log that is currently complete (ready to hand in).
-- Uses Compat_IsComplete(questID) (C_QuestLog.IsComplete on retail, the
-- reliable documented way to check turn-in status there -- the isComplete
-- field on GetInfo() is not always populated correctly).
local function GetTurnInQuests(forceAllZones)
	local quests = {}
	local numEntries = Compat_GetNumEntries()
	local zoneOnly = not forceAllZones and XalsQuestCompassDB.currentZoneOnly
	local playerMapID = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")

	-- The quest log itself groups every entry under a zone/category header
	-- row (isHeader = true, title = the zone/category name) - usually a more
	-- reliable zone source than GetQuestWaypointCoords (which can come back
	-- nil for quests with no on-map turn-in location). Some quests (campaign/
	-- story quests especially) don't sit under a normal zone header at all
	-- though, so fall back to the player's own current zone - a ready-to-
	-- turn-in quest is almost always right where you're already standing.
	local currentHeaderName = nil
	local playerZoneName = nil
	if playerMapID then
		local playerMapInfo = C_Map.GetMapInfo(playerMapID)
		playerZoneName = playerMapInfo and playerMapInfo.name
	end
	-- C_Map can come back with an unhelpful name (or the wrong sub-map
	-- entirely) inside dynamic content like a scenario or rare-hunt event -
	-- GetRealZoneText() is the old, blunt "what zone is the player actually
	-- standing in" API and isn't thrown off by that, so it's used as a
	-- cross-check/fallback rather than trusting C_Map alone.
	local realZoneText = GetRealZoneText and GetRealZoneText()
	if realZoneText and realZoneText ~= "" then
		playerZoneName = realZoneText
	end

	for i = 1, numEntries do
		local questID, title, isHeader, isHidden, frequency = Compat_GetQuestEntry(i)
		if isHeader then
			currentHeaderName = title
		end
		if questID and not isHeader and not isHidden and questID > 0 and Compat_IsComplete(questID) then
			local info = { questID = questID, title = title, zoneName = currentHeaderName or playerZoneName }

			if USE_MAP_LOCATION then
				-- Only quests in the player's current zone get location data at
				-- all on Classic (see Compat_GetQuestMapXY) - everything else
				-- falls into the same "no data" bucket as retail's off-continent
				-- case, both here and in the sort below.
				local x, y
				if playerMapID then x, y = Compat_GetQuestMapXY(questID, playerMapID) end
				if x and y then
					local pos = C_Map.GetPlayerMapPosition(playerMapID, "player")
					local px, py
					if pos then px, py = pos:GetXY() end
					if px and py then
						local dx, dy = x - px, y - py
						info.ttt_classicSameZone = true
						info.ttt_classicSortDist = dx * dx + dy * dy
					end
				end
				if IS_FOREVER and playerMapID then
					pcall(ForeverApplyDistance, info, questID, playerMapID, x, y)
				end

				if not (zoneOnly and playerMapID) or info.ttt_classicSameZone
					or QuestIsInThisZone(questID, currentHeaderName, playerMapID, playerZoneName) then
					table.insert(quests, info)
				end
			else
				local dOk, distSq, onContinent = pcall(C_QuestLog.GetDistanceSqToQuest, questID)
				if dOk then
					info.ttt_distSq = distSq
					info.ttt_onContinent = onContinent
				end

				-- Expiration warning - daily/weekly quests still reset even
				-- once ready to turn in, so a stale one can reset out from
				-- under you before you get to it. (World Quests deliberately
				-- excluded - they auto-complete on their own the moment the
				-- objective is done, so they never actually sit in the
				-- ready-to-turn-in list the way a normal quest does.)
				local questFrequency = Enum and Enum.QuestFrequency
				if questFrequency and frequency == questFrequency.Daily then
					local rOk, secondsLeft = pcall(GetQuestResetTime)
					if rOk and secondsLeft and secondsLeft > 0 then
						info.minutesLeft = math.floor(secondsLeft / 60)
					end
				elseif questFrequency and frequency == questFrequency.Weekly and C_DateAndTime then
					local rOk, secondsLeft = pcall(C_DateAndTime.GetSecondsUntilWeeklyReset)
					if rOk and secondsLeft and secondsLeft > 0 then
						info.minutesLeft = math.floor(secondsLeft / 60)
					end
				end

				-- Zone-only means zone-only: a quest nothing can place in
				-- this zone is left out.
				if not (zoneOnly and playerMapID)
					or QuestIsInThisZone(questID, currentHeaderName, playerMapID, playerZoneName) then
					table.insert(quests, info)
				end
			end
		end
	end

	table.sort(quests, function(a, b)
		if USE_MAP_LOCATION then
			-- Forever: real yards (own zone or a remembered spot) sort first, nearest first.
			local aYd = a.ttt_onContinent and a.ttt_distSq
			local bYd = b.ttt_onContinent and b.ttt_distSq
			if aYd and bYd then
				return aYd < bYd
			elseif aYd then
				return true
			elseif bYd then
				return false
			end
			local aHas = a.ttt_classicSameZone and a.ttt_classicSortDist
			local bHas = b.ttt_classicSameZone and b.ttt_classicSortDist
			if aHas and bHas then
				return a.ttt_classicSortDist < b.ttt_classicSortDist
			elseif aHas and not bHas then
				return true
			elseif bHas and not aHas then
				return false
			end
			return (a.title or "") < (b.title or "")
		end
		local aHas = a.ttt_distSq and a.ttt_onContinent
		local bHas = b.ttt_distSq and b.ttt_onContinent
		if aHas and bHas then
			return a.ttt_distSq < b.ttt_distSq
		elseif aHas and not bHas then
			return true
		elseif bHas and not aHas then
			return false
		end
		return (a.title or "") < (b.title or "")
	end)

	return quests
end
XQC.GetReadyQuests = GetTurnInQuests

-------------------------------------------------
-- Quest card
-------------------------------------------------
-- One ready quest at a time on a raised card (closest first); the mouse wheel
-- over the card flips through the others.

local WINDOW_WIDTH = 360
local CARD_WIDTH = WINDOW_WIDTH - 32
local BODY_TOP = 58 -- from the window's top to the card's top (title + header bar)
local CARD_PAD = 14
local EMPTY_CARD_HEIGHT = 74
local MAX_DOTS = 12

local function SaveWindowPoint()
	local point, _, relPoint, x, y = QTT:GetPoint()
	XalsQuestCompassDB.point = { point, relPoint, x, y }
end

local function CreateCard(parent)
	local Brand = XQC.BrandStyle
	local card = CreateFrame("Frame", nil, parent)
	card:SetSize(CARD_WIDTH, EMPTY_CARD_HEIGHT)
	card:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
	card:EnableMouse(true)
	card:EnableMouseWheel(true)
	-- The card covers most of the window, so Shift+drag has to work on it too.
	card:RegisterForDrag("LeftButton")
	card:SetScript("OnDragStart", function() if IsShiftKeyDown() then QTT:StartMoving() end end)
	card:SetScript("OnDragStop", function() QTT:StopMovingOrSizing(); SaveWindowPoint() end)

	local fill = card:CreateTexture(nil, "BACKGROUND")
	fill:SetAllPoints()
	fill:SetColorTexture(CardColor())
	Brand.Rim(card, "tileOn", card, 4, 16)

	-- Distance, big, on the title's line.
	local distText = card:CreateFontString(nil, "OVERLAY")
	distText:SetFont(Brand.TITLE_FONT_PATH, 22, "")
	distText:SetTextColor(Brand.HEADER_COLOR[1], Brand.HEADER_COLOR[2], Brand.HEADER_COLOR[3], 1)
	if not Brand.IS_LIGHT then
		distText:SetShadowOffset(2, -2)
		distText:SetShadowColor(0, 0, 0, 1)
	end
	distText:SetPoint("TOPRIGHT", card, "TOPRIGHT", -CARD_PAD, -CARD_PAD)
	distText:SetJustifyH("RIGHT")
	card.distText = distText

	local title = card:CreateFontString(nil, "OVERLAY")
	title:SetFontObject(rowNameFontObj)
	title:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -CARD_PAD)
	title:SetJustifyH("LEFT")
	title:SetWordWrap(true)
	title:SetMaxLines(2)
	card.title = title

	local zoneText = card:CreateFontString(nil, "OVERLAY")
	zoneText:SetFontObject(rowBodyFontObj)
	zoneText:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
	zoneText:SetJustifyH("LEFT")
	zoneText:SetTextColor(Brand.DESC_COLOR[1], Brand.DESC_COLOR[2], Brand.DESC_COLOR[3])
	card.zoneText = zoneText

	local bar = Brand.DrawDivider(card, 0, 0, 1)
	card.bar = bar

	local buttonWidth = math.floor((CARD_WIDTH - CARD_PAD * 2 - 10) / 2)
	local navBtn = Brand.MakeButton(card, "Navigate", buttonWidth, 28, function()
		if not card.questID then return end
		if currentNavQuestID == card.questID then
			StopNavigating()
		else
			NavigateToQuest(card.questID, card.title:GetText())
		end
		RefreshList()
	end)
	navBtn:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", CARD_PAD, 12)
	card.navBtn = navBtn

	local trackBtn = Brand.MakeButton(card, "Track", buttonWidth, 28, function()
		if not card.questID then return end
		if Compat_GetQuestWatchType(card.questID) then
			Compat_RemoveQuestWatch(card.questID)
		else
			Compat_AddQuestWatch(card.questID)
		end
		RefreshList()
	end)
	trackBtn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -CARD_PAD, 12)
	card.trackBtn = trackBtn

	local emptyText = card:CreateFontString(nil, "OVERLAY")
	emptyText:SetFontObject(rowNameFontObj)
	emptyText:SetPoint("CENTER", card, "CENTER", 0, 0)
	emptyText:SetTextColor(Brand.DESC_COLOR[1], Brand.DESC_COLOR[2], Brand.DESC_COLOR[3])
	emptyText:SetText("No quests ready to turn in")
	card.emptyText = emptyText

	card:SetScript("OnEnter", function(self)
		if not self.questID then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(self.title:GetText() or "", 1, 1, 1)
		AddRewardPreviewLines(GameTooltip, self.questID)
		GameTooltip:AddLine("Track adds it to your objective tracker.", 0.7, 0.7, 0.7, true)
		GameTooltip:AddLine("Navigate points the on-screen arrow at it.", 0.7, 0.7, 0.7, true)
		GameTooltip:Show()
	end)
	card:SetScript("OnLeave", function() GameTooltip:Hide() end)

	return card
end

-- Fills the card (nil = the empty message) and returns the height it needs.
local function UpdateCard(card, info)
	card.questID = info and info.questID or nil
	local has = info ~= nil
	card.emptyText:SetShown(not has)
	card.title:SetShown(has)
	card.zoneText:SetShown(has)
	card.distText:SetShown(has)
	card.bar:SetShown(has)
	card.navBtn:SetShown(has)
	card.trackBtn:SetShown(has)
	if not has then
		card:SetHeight(EMPTY_CARD_HEIGHT)
		return EMPTY_CARD_HEIGHT
	end

	local distance = FormatDistance(info)
	if distance ~= "far away" then distance = distance:gsub(" away$", "") end
	card.distText:SetText(distance)

	local distanceWidth = card.distText:GetStringWidth() or 0
	card.title:SetWidth(CARD_WIDTH - CARD_PAD * 2 - distanceWidth - 10)
	card.title:SetText(info.title or "Unknown Quest")

	-- Daily/weekly quests still reset even once ready to turn in - warn once
	-- under an hour is left so a stale one doesn't reset on you.
	local zoneLine = info.zoneName or ""
	if info.minutesLeft and info.minutesLeft <= 60 then
		zoneLine = zoneLine .. string.format("  |cffff5555resets in %dm|r", info.minutesLeft)
	end
	card.zoneText:SetText(zoneLine)

	local isTracked = Compat_GetQuestWatchType(info.questID) and true or false
	local isNavigating = (currentNavQuestID and currentNavQuestID == info.questID) and true or false
	card.navBtn.label:SetText(isNavigating and "Navigating" or "Navigate")
	card.navBtn:SetSelected(true) -- the card's main action always wears the lit pill
	card.trackBtn.label:SetText(isTracked and "Tracking" or "Track")
	card.trackBtn:SetSelected(isTracked)

	if isTracked or isNavigating then
		card.title:SetTextColor(MOCKUP_GREEN[1], MOCKUP_GREEN[2], MOCKUP_GREEN[3])
	else
		card.title:SetTextColor(GetDefaultTitleColor())
	end

	local textHeight = (card.title:GetStringHeight() or 16) + 3 + (card.zoneText:GetStringHeight() or 12)
	textHeight = math.max(textHeight, 28)
	card.bar:ClearAllPoints()
	card.bar:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD - 4, -(CARD_PAD + textHeight + 8))
	card.bar:SetWidth(CARD_WIDTH - (CARD_PAD - 4) * 2)
	local height = CARD_PAD + textHeight + 8 + 10 + 8 + 28 + 12
	card:SetHeight(height)
	return height
end

local function StepQuest(delta)
	currentDisplayIndex = currentDisplayIndex + (delta < 0 and 1 or -1)
	RefreshList()
end

-- Small dots under the card show which of the ready quests is on screen.
local function UpdateDots(count, current)
	local Brand = XQC.BrandStyle
	local shown = (count > 1 and count <= MAX_DOTS) and count or 0
	local x = -((shown - 1) * 13) / 2
	for i = 1, MAX_DOTS do
		local dot = QTT.dots[i]
		if i <= shown then
			local c = (i == current) and Brand.HEADER_COLOR or Brand.DESC_COLOR
			dot:SetVertexColor(c[1], c[2], c[3], 1)
			dot:SetAlpha(i == current and 1 or 0.45)
			dot:ClearAllPoints()
			dot:SetPoint("CENTER", QTT.card, "BOTTOM", x + (i - 1) * 13, -12)
			dot:Show()
		else
			dot:Hide()
		end
	end
end

-------------------------------------------------
-- Minimize
-------------------------------------------------
-- Minimizing puts the window away and leaves the floating icon in its place.
-- Clicking the window's title does it; clicking the icon brings the window back.
function XQC.ToggleMinimized()
	XalsQuestCompassDB.minimized = true
	QTT:Hide()
	RefreshList()
end

--------------------------------------------------- Refresh
-------------------------------------------------

function RefreshList()
	-- questArea is one of the last elements built in CreateMainFrame, so
	-- checking for it confirms the window actually finished constructing.
	if not QTT or not QTT.questArea then return end

	if UpdateRouteFooter then UpdateRouteFooter() end

	local quests = GetTurnInQuests()

	-- Whether either the floating icon or the window is on screen - while
	-- minimized, QTT stays hidden and the icon is what's showing.
	local function IsCompactShown()
		if XQC.compactIcon and XQC.compactIcon:IsShown() then return true end
		return QTT:IsShown()
	end

	if XalsQuestCompassDB.readySound and #quests > lastReadyCount then
		pcall(PlaySound, SOUNDKIT.READY_CHECK, "Master")
	end
	if XalsQuestCompassDB.autoShow and (#quests > lastReadyCount) and not IsCompactShown() then
		-- Auto-Show always minimizes on its own, so it never takes over the
		-- screen at a random moment.
		XalsQuestCompassDB.minimized = true
		QTT:Hide()
	end

	-- Optionally auto-navigate to the nearest one when the set of ready quests
	-- changes and nothing is currently being navigated to.
	if XalsQuestCompassDB.autoNavigateNearest and #quests > 0 and (#quests ~= lastReadyCount) then
		if not currentNavQuestID then
			NavigateToQuest(quests[1].questID, quests[1].title)
		end
	end

	-- New quests re-sort by distance every refresh, so reset the display cursor
	-- when the count changes instead of carrying over a stale index.
	if #quests ~= lastReadyCount then
		currentDisplayIndex = 1
	end
	lastReadyCount = #quests

	-- The floating icon is what sits on screen whenever the window is closed.
	if not QTT:IsShown() then
		XQC.UpdateCompactIcon(quests)
		return
	end
	if XQC.compactIcon then XQC.compactIcon:Hide() end


	if #quests == 0 then
		currentDisplayIndex = 0
	else
		if currentDisplayIndex > #quests then currentDisplayIndex = 1 end
		if currentDisplayIndex < 1 then currentDisplayIndex = #quests end
	end

	-- Fade When Empty: fully invisible and click-through with nothing ready.
	-- EnableMouse(false) matters too - SetAlpha(0) alone would leave an
	-- invisible clickable dead zone.
	if XalsQuestCompassDB.fadeWhenEmpty and #quests == 0 then
		QTT:SetAlpha(0)
		QTT:EnableMouse(false)
		QTT.questArea:Hide()
	else
		QTT:SetAlpha(1)
		QTT:EnableMouse(true)
		QTT.questArea:Show()
	end

	QTT.countPill:SetShown(#quests > 0)
	if #quests > 0 then
		QTT.countPill.label:SetText(string.format("%d / %d", currentDisplayIndex, #quests))
	end

	local cardHeight = UpdateCard(QTT.card, quests[currentDisplayIndex])
	UpdateDots(#quests, currentDisplayIndex)

	local worth = XQC.ReadyWorthText(quests)
	local worthHeight = 0
	QTT.worthText:SetShown(worth ~= nil)
	if worth then
		QTT.worthText:SetText(worth)
		worthHeight = (QTT.worthText:GetStringHeight() or 12) + 8
	end

	-- Window hugs its content: header, card, dots, totals, footer.
	QTT:SetHeight(BODY_TOP + XQC.BrandStyle.StyleLayout().bodyDrop + cardHeight + 24 + worthHeight + 28 + 16)
end

-------------------------------------------------
-- Route planning ("Route All")
-------------------------------------------------
-- Computes an ordered, multi-stop route through every ready-to-turn-in quest
-- (across all zones, ignoring the "This Zone Only" filter - that's the whole
-- point of this feature) and walks the player through it stop by stop.
--
-- Quests are converted to "world" points via C_Map.GetWorldPosFromMapPos,
-- which returns a per-continent yard-space position and is present and
-- unrestricted on Retail, MoP Classic, and Classic Era alike - so this
-- doesn't need HereBeDragons or any other optional library the way Xal's
-- Xpedited Routes' gathering routes do (that addon's routes are actually
-- single-zone only; HereBeDragons there is just a more accurate same-zone
-- distance formula, not cross-zone stitching). On Classic,
-- GetQuestWaypointCoords only has coordinates for quests in the player's
-- CURRENT zone (see its comment above), so Route All there covers what's
-- locatable right now; clicking it again after traveling picks up newly-
-- locatable quests. Retail covers every quest regardless of zone or
-- continent in one pass.

local STOP_CLUSTER_YARDS = 20 -- quests within this distance of each other are treated as one stop
local CROSS_CONTINENT_DISTANCE = 1e9 -- world positions from different continents aren't directly comparable; this just keeps greedy ordering from jumping continents until it has to
local MAX_TWO_OPT_STOPS = 60
local MAX_TWO_OPT_PASSES = 8

local activeRoute = nil -- { stops = { {continentID, wx, wy, quests = {{questID,title},...}}, ... }, cursor = 1 }

-- Converts a quest's normalized map position into a comparable world-space
-- point (continentID + yards), pcall-guarded since GetWorldPosFromMapPos is
-- documented as able to return nothing for a handful of edge-case zones.
local function GetWorldPoint(uiMapID, x, y)
	if not uiMapID or not x or not y then return nil end
	local ok, continentID, worldPos = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, CreateVector2D(x, y))
	if not ok or not continentID or not worldPos then return nil end
	local wx, wy = worldPos:GetXY()
	if not wx then return nil end
	return continentID, wx, wy
end

local function GetPlayerWorldPoint()
	local uiMapID = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	if not uiMapID then return nil end
	local pos = C_Map.GetPlayerMapPosition(uiMapID, "player")
	if not pos then return nil end
	local px, py = pos:GetXY()
	if not px then return nil end
	return GetWorldPoint(uiMapID, px, py)
end

local function WorldDistance(a, b)
	if not a or not b or a.continentID ~= b.continentID then return CROSS_CONTINENT_DISTANCE end
	local dx, dy = a.wx - b.wx, a.wy - b.wy
	return math.sqrt(dx * dx + dy * dy)
end

-- Same greedy-nearest-then-2-opt shape already proven in Xal's Xpedited
-- Routes' PathPlanner.lua, adapted to work on world-space stops instead of
-- single-zone node coordinates.
local function BuildGreedyOrder(startPoint, stops)
	local pool = {}
	for i, s in ipairs(stops) do pool[i] = s end
	local order = {}
	local at = startPoint
	while #pool > 0 do
		local nearestSlot, nearestDist = 1, math.huge
		for slot, candidate in ipairs(pool) do
			local d = WorldDistance(at, candidate)
			if d < nearestDist then
				nearestDist, nearestSlot = d, slot
			end
		end
		local chosen = table.remove(pool, nearestSlot)
		table.insert(order, chosen)
		at = chosen
	end
	return order
end

local function ImproveWithTwoOpt(startPoint, order)
	local n = #order
	if n < 3 or n > MAX_TWO_OPT_STOPS then return order end

	local function pointAt(index)
		if index == 0 then return startPoint end
		return order[index]
	end

	for pass = 1, MAX_TWO_OPT_PASSES do
		local changed = false
		for i = 1, n - 1 do
			local prev = pointAt(i - 1)
			for j = i + 1, n do
				local nextIndex = j + 1
				if nextIndex <= n then
					local a, b, after = pointAt(i), pointAt(j), pointAt(nextIndex)
					local currentCost = WorldDistance(prev, a) + WorldDistance(b, after)
					local swappedCost = WorldDistance(prev, b) + WorldDistance(a, after)
					if swappedCost < currentCost - 0.01 then
						local lo, hi = i, j
						while lo < hi do
							order[lo], order[hi] = order[hi], order[lo]
							lo, hi = lo + 1, hi - 1
						end
						changed = true
					end
				end
			end
		end
		if not changed then break end
	end
	return order
end

-- Gathers every ready-to-turn-in quest with a resolvable world position, and
-- separates out the ones that don't have one (e.g. no map POI at all) so
-- they can be surfaced separately rather than silently dropped.
local function BuildRouteStops()
	local located, unlocated = {}, {}

	for _, info in ipairs(GetTurnInQuests(true)) do
		local uiMapID, x, y = GetQuestWaypointCoords(info.questID)
		local continentID, wx, wy = GetWorldPoint(uiMapID, x, y)
		if continentID and wx and wy then
			table.insert(located, { questID = info.questID, title = info.title, continentID = continentID, wx = wx, wy = wy })
		else
			table.insert(unlocated, info)
		end
	end

	-- Cluster quests that are close together (same NPC, or a hub of several
	-- quest-givers a few steps apart) into a single stop, so the route
	-- doesn't send the player back and forth between adjacent quest-givers.
	local stops = {}
	for _, q in ipairs(located) do
		local placed = false
		for _, stop in ipairs(stops) do
			if stop.continentID == q.continentID then
				local dx, dy = q.wx - stop.wx, q.wy - stop.wy
				if math.sqrt(dx * dx + dy * dy) <= STOP_CLUSTER_YARDS then
					table.insert(stop.quests, { questID = q.questID, title = q.title })
					placed = true
					break
				end
			end
		end
		if not placed then
			table.insert(stops, {
				continentID = q.continentID, wx = q.wx, wy = q.wy,
				quests = { { questID = q.questID, title = q.title } },
			})
		end
	end

	return stops, unlocated
end

local function CurrentStop()
	if not activeRoute then return nil end
	return activeRoute.stops[activeRoute.cursor]
end

local function QuestIDInCurrentStop(questID)
	local stop = CurrentStop()
	if not stop then return false end
	for _, q in ipairs(stop.quests) do
		if q.questID == questID then return true end
	end
	return false
end

function UpdateRouteFooter()
	if not QTT or not QTT.routeAllBtn then return end
	local running = activeRoute ~= nil
	if running then
		local stop = CurrentStop()
		local n = stop and #stop.quests or 0
		QTT.routeStatusText:SetText(string.format("Stop %d/%d (%d quest%s)", activeRoute.cursor, #activeRoute.stops, n, n == 1 and "" or "s"))

	end
	QTT.routeStatusText:SetShown(running)
	QTT.routeSkipBtn:SetShown(running)
	QTT.routeCancelBtn:SetShown(running)
	QTT.routeAllBtn:SetShown(not running)

	QTT.zoneSwitch:SetShown(not running)
	QTT.zoneLabel:SetShown(not running)
	-- Only when it differs: SetChecked jumps the knob, which would cut off the slide after a click.
	local zoneOnly = XalsQuestCompassDB.currentZoneOnly and true or false
	if QTT.zoneSwitch:GetChecked() ~= zoneOnly then QTT.zoneSwitch:SetChecked(zoneOnly) end
end
local function NavigateToCurrentStop()
	local stop = CurrentStop()
	if not stop then return end
	local title = stop.quests[1].title
	if #stop.quests > 1 then
		title = string.format("%s (+%d more)", title, #stop.quests - 1)
	end
	NavigateToQuest(stop.quests[1].questID, title)
end

local function StopRoute(silent)
	if not activeRoute then return end
	activeRoute = nil
	if not silent then
		print("|cff33ff99Xal's Quest Compass:|r Route cancelled.")
	end
	UpdateRouteFooter()
end

local function AdvanceRoute()
	if not activeRoute then return end
	activeRoute.cursor = activeRoute.cursor + 1
	if activeRoute.cursor > #activeRoute.stops then
		print("|cff33ff99Xal's Quest Compass:|r Route complete!")
		StopRoute(true)
		return
	end
	print(string.format("|cff33ff99Xal's Quest Compass:|r Next stop: |cffffff00%d/%d|r", activeRoute.cursor, #activeRoute.stops))
	NavigateToCurrentStop()
	UpdateRouteFooter()
end

local function SkipStop()
	if not activeRoute then return end
	print("|cff33ff99Xal's Quest Compass:|r Stop skipped.")
	AdvanceRoute()
end

-- Drops a quest from the route wherever it currently sits (normally the
-- current stop) without treating it as a success - used both for a
-- confirmed turn-in (see HandleQuestTurnedIn) and for a quest just
-- disappearing some other way (abandoned, expired, reset). If that empties
-- the current stop, the route advances on its own.
local function RemoveQuestFromRoute(questID)
	if not activeRoute or not questID then return end
	local stop = CurrentStop()
	if not stop then return end
	local removed = false
	for i = #stop.quests, 1, -1 do
		if stop.quests[i].questID == questID then
			table.remove(stop.quests, i)
			removed = true
		end
	end
	if removed then
		if #stop.quests == 0 then
			AdvanceRoute()
		else
			UpdateRouteFooter()
		end
	end
end

-- QUEST_TURNED_IN fires synchronously, before the quest log itself has been
-- rebuilt (it's flagged SynchronousEvent in Blizzard's own API docs), so the
-- actual route-state change is deferred one frame rather than trusting
-- anything about quest-log state inside this handler.
local function HandleQuestTurnedIn(questID)
	if not activeRoute or not questID then return end
	if not QuestIDInCurrentStop(questID) then return end
	C_Timer.After(0, function()
		RemoveQuestFromRoute(questID)
	end)
end

-- Self-heal backstop: if a quest silently left the log some other way (no
-- QUEST_TURNED_IN, no QUEST_REMOVED caught for some reason), this notices on
-- the next general quest-log update and drops it, so the route can never get
-- permanently stuck waiting on a quest that's already gone.
local function ValidateRouteAgainstLog()
	if not activeRoute then return end
	local stop = CurrentStop()
	if not stop then return end

	local stillInLog = {}
	local numEntries = Compat_GetNumEntries()
	for i = 1, numEntries do
		local questID = Compat_GetQuestEntry(i)
		if questID then stillInLog[questID] = true end
	end

	local anyGone = false
	for i = #stop.quests, 1, -1 do
		if not stillInLog[stop.quests[i].questID] then
			table.remove(stop.quests, i)
			anyGone = true
		end
	end
	if anyGone then
		if #stop.quests == 0 then
			AdvanceRoute()
		else
			UpdateRouteFooter()
		end
	end
end

-- When the player interacts with an NPC that turns out to also hold a
-- LATER stop's quest(s), pull those into the current stop so one visit
-- resolves everything that NPC can give right now instead of the route
-- sending the player back a second time. Uses the same GetActiveQuests
-- call already relied on for auto turn-in above.
local function MergeGossipQuestsIntoCurrentStop()
	if not activeRoute then return end
	if not (C_GossipInfo and C_GossipInfo.GetActiveQuests) then return end
	local stop = CurrentStop()
	if not stop then return end

	local ok, list = pcall(C_GossipInfo.GetActiveQuests)
	if not ok or not list then return end

	local hereIDs = {}
	for _, q in ipairs(list) do
		if q.questID then hereIDs[q.questID] = true end
	end
	if not next(hereIDs) then return end

	local mergedAny = false
	for laterIdx = activeRoute.cursor + 1, #activeRoute.stops do
		local laterStop = activeRoute.stops[laterIdx]
		for i = #laterStop.quests, 1, -1 do
			if hereIDs[laterStop.quests[i].questID] then
				table.insert(stop.quests, laterStop.quests[i])
				table.remove(laterStop.quests, i)
				mergedAny = true
			end
		end
	end
	if mergedAny then
		for laterIdx = #activeRoute.stops, activeRoute.cursor + 1, -1 do
			if #activeRoute.stops[laterIdx].quests == 0 then
				table.remove(activeRoute.stops, laterIdx)
			end
		end
		UpdateRouteFooter()
	end
end

local function StartRoute()
	local stops, unlocated = BuildRouteStops()
	if #stops == 0 then
		if #unlocated > 0 then
			print("|cffff9900Xal's Quest Compass:|r Couldn't find a location for any ready quest right now - use Navigate on individual quests instead.")
		else
			print("|cff33ff99Xal's Quest Compass:|r No quests are ready to turn in.")
		end
		return
	end

	local startPoint = GetPlayerWorldPoint()
	local order = stops
	if startPoint then
		order = BuildGreedyOrder(startPoint, stops)
		order = ImproveWithTwoOpt(startPoint, order)
	end

	activeRoute = { stops = order, cursor = 1 }
	NavigateToCurrentStop()

	local msg = string.format("|cff33ff99Xal's Quest Compass:|r Route started - |cff00ff00%d|r stop%s.", #order, #order == 1 and "" or "s")
	if #unlocated > 0 then
		msg = msg .. string.format(" (%d quest%s couldn't be routed - use Navigate individually.)", #unlocated, #unlocated == 1 and "" or "s")
	end
	print(msg)

	UpdateRouteFooter()
end

-------------------------------------------------
-- Options panel
-------------------------------------------------

-- Settings panel typography standard (confirmed 2026-08-09, applies to every
-- panel in every addon): Blizzard's template default (~10px) is too small
-- against busy WoW terrain. Description/help text bumps to 13px, brighter
-- label text (slider labels, Low/High endpoints, checkbox labels) bumps to
-- 14px. Read the current font via :GetFont() and re-apply at the new size
-- rather than assuming a starting size.
local PANEL_DESC_FONT_SIZE = 13
local PANEL_LABEL_FONT_SIZE = 14
-- The left margin for the first element in any card chain (a header or a
-- leading button like Behavior's "Open Window"). NEVER anchor a first
-- element at x=0 - a panel can end up wrapped in a scrollable ScrollFrame
-- (see CreateScrollableSection) at any point, now or later, and x=0 sits
-- exactly flush against that frame's clip edge, silently clipping the left
-- edge off every line of text chained beneath it. This bit Font's Size
-- slider, then Behavior's entire card list, both from the same root cause
-- - a shared named constant instead of a bare "8"/"0" typed by hand at
-- each call site is what actually stops it from recurring a third time.
local CARD_LEFT_MARGIN = 22
local function BumpFont(fs, size)
	local font, _, flags = fs:GetFont()
	fs:SetFont(font, size, flags)
	-- The slider templates' own label color is a fixed white, unreadable on a light skin.
	local c = XQC.BrandStyle.DESC_COLOR
	fs:SetTextColor(c[1], c[2], c[3])
end

local function CreateOptionsPanel()
	local Brand = XQC.BrandStyle
	local panel = CreateFrame("Frame")
	panel.name = "Xal's Quest Compass"

	-- Bare content only - NO title/border/background of its own. This exact
	-- frame gets reused in two different contexts (Blizzard's native Settings
	-- canvas, and the standalone window's content area below), and each of
	-- those already provides its own chrome - matching Routes' actual
	-- rootPanel, which has no Brand.Title/border either for the same reason.
	-- Giving this panel its own header too just stacked a second title/button
	-- row on top of the standalone window's, overlapping visibly.

	-- Everything scrolls, so settings can never
	-- get cut off no matter how tall this panel grows -- Blizzard's Settings
	-- canvas does NOT auto-scroll custom content on its own, which is exactly
	-- why the Window Scale slider was invisible/unreachable once this panel
	-- grew past the visible area (fixed 2026-08-07).
	local scrollFrame = CreateFrame("ScrollFrame", "XalsQuestCompassOptionsScrollFrame", panel, "UIPanelScrollFrameTemplate")
	scrollFrame:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
	-- Right: safe margin PLUS room for the scrollbar itself (~20px), not just
	-- the margin alone. Bottom: was hardcoded to 4px - nowhere close to the
	-- 14px safe margin, so scrolled content could sit flush against/behind
	-- the border instead of clear of it.
	scrollFrame:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -(Brand.SAFE_MARGIN + 20), Brand.SAFE_MARGIN)

	local scrollChild = CreateFrame("Frame", nil, scrollFrame)
	scrollChild:SetSize(340, 700) -- generously tall; scrolling handles the rest, so this never needs to be exact
	scrollFrame:SetScrollChild(scrollChild)

	-- Same welcome splash as the standalone window's own Home tab (icon,
	-- intro paragraphs, dedication) - this native Blizzard AddOns page had
	-- none of it before, just the bare controls below. "Open Settings"
	-- nestled in the gap between the body text and the dedication (same
	-- blank space the standalone Home tab already has there) is this page's
	-- own way to reach the standalone window - the addon's real, primary
	-- settings menu (same one the minimap button opens) - since this native
	-- page is the slower-to-navigate, secondary way in.
	-- Read fresh each time (not cached) so a live skin change can rebuild the text.
	local function Highlight(text)
		return string.format("|cff%02x%02x%02x", math.floor(Brand.HEADER_COLOR[1] * 255 + 0.5),
			math.floor(Brand.HEADER_COLOR[2] * 255 + 0.5), math.floor(Brand.HEADER_COLOR[3] * 255 + 0.5)) .. text .. "|r"
	end
	local function PurpleHighlight(text) return "|cffa335ee" .. text .. "|r" end
	local HOME_BODY_WIDTH = 300
	local function Body1Text()
		return "Quests pile up complete in your log and it's easy to lose track of which ones are actually ready to hand in. I built this addon to fix exactly that - a clean list of what's ready, sorted by distance, with one click to "
			.. Highlight("navigate") .. " and one click to " .. Highlight("track") .. "."
	end
	local function Body2Text()
		return Highlight("Route All") .. " takes it further: one button plans a route through everything you're ready to turn in and walks you through it, stop by stop."
	end

	local homeIcon = scrollChild:CreateTexture(nil, "ARTWORK")
	homeIcon:SetSize(120, 120)
	-- Centered on the real PANEL width, not scrollChild's own narrow fixed
	-- width (340px) - scrollChild sits flush-left inside the actual visible
	-- area, so anchoring center-point content to it (instead of panel)
	-- centered everything inside that narrow box, not the real page,
	-- reading as pushed off to the left (caught via screenshot).
	homeIcon:SetPoint("TOP", panel, "TOP", 0, 0)
	homeIcon:SetTexture("Interface\\AddOns\\" .. ADDON_NAME .. "\\Textures\\MinimapIcon_v3.png")

	local homeLead = Brand.FS(scrollChild, "Thanks for using Xal's Quest Compass.", "Fonts\\FRIZQT__.TTF", 20, "",
		Brand.HEADER_COLOR[1], Brand.HEADER_COLOR[2], Brand.HEADER_COLOR[3])
	homeLead:SetPoint("TOP", homeIcon, "BOTTOM", 0, -10)
	homeLead:SetWidth(HOME_BODY_WIDTH)
	homeLead:SetJustifyH("CENTER")
	homeLead:SetWordWrap(true)

	local homeRule = Brand.T(scrollChild, 0, 0, 60, Brand.LINE_THICKNESS,
		Brand.HEADER_COLOR[1], Brand.HEADER_COLOR[2], Brand.HEADER_COLOR[3], 1)
	homeRule:ClearAllPoints()
	homeRule:SetPoint("TOP", homeLead, "BOTTOM", 0, -10)

	local homeBody1 = Brand.FS(scrollChild, Body1Text(),
		"Interface\\AddOns\\" .. ADDON_NAME .. "\\Fonts\\FiraSans-Medium.ttf", 13, "",
		Brand.BODY_COLOR[1], Brand.BODY_COLOR[2], Brand.BODY_COLOR[3])
	homeBody1:SetPoint("TOP", homeRule, "BOTTOM", 0, -14)
	homeBody1:SetWidth(HOME_BODY_WIDTH)
	homeBody1:SetJustifyH("CENTER")
	homeBody1:SetWordWrap(true)

	local homeBody2 = Brand.FS(scrollChild, Body2Text(),
		"Interface\\AddOns\\" .. ADDON_NAME .. "\\Fonts\\FiraSans-Medium.ttf", 13, "",
		Brand.BODY_COLOR[1], Brand.BODY_COLOR[2], Brand.BODY_COLOR[3])
	homeBody2:SetPoint("TOP", homeBody1, "BOTTOM", 0, -12)
	homeBody2:SetWidth(HOME_BODY_WIDTH)
	homeBody2:SetJustifyH("CENTER")
	homeBody2:SetWordWrap(true)

	-- The button sits in its own slot: this page is built once, so a style change
	-- swaps in a freshly built button while the text under it stays anchored.
	local buttonSlot = CreateFrame("Frame", nil, scrollChild)
	buttonSlot:SetSize(150, 26)
	buttonSlot:SetPoint("TOP", homeBody2, "BOTTOM", 0, -22)
	local openSettingsBtn
	local function BuildOpenButton()
		if openSettingsBtn then openSettingsBtn:Hide() end
		openSettingsBtn = Brand.MakeButton(buttonSlot, "Open Settings", 150, 26, function()
			if XQC.OpenOptions then XQC.OpenOptions() end
		end)
		openSettingsBtn:SetPoint("CENTER", buttonSlot, "CENTER", 0, 0)
	end
	BuildOpenButton()

	local homeDedication = Brand.FS(scrollChild,
		"This one's for " .. PurpleHighlight('"Jo"')
			.. " \194\183 my go-to traveling companion, dungeons and everything else. \"Oops, dang it, didn't turn that in\" one too many times, so I built this to help you out in-game the way you make my adventuring a whole lot more pleasant.\nHere you go, friend.",
		"Fonts\\FRIZQT__.TTF", 12, "", Brand.HEADER_COLOR[1], Brand.HEADER_COLOR[2], Brand.HEADER_COLOR[3])
	homeDedication:SetPoint("TOP", buttonSlot, "BOTTOM", 0, -22)
	homeDedication:SetWidth(HOME_BODY_WIDTH)
	homeDedication:SetJustifyH("CENTER")
	homeDedication:SetWordWrap(true)

	-- Re-colors this page after a live skin or style change (the page itself is
	-- built once, so unlike the settings window it can't just be rebuilt).
	function panel.ApplySkin()
		local H, B = Brand.HEADER_COLOR, Brand.BODY_COLOR
		homeLead:SetTextColor(H[1], H[2], H[3], 1)
		homeRule:SetColorTexture(H[1], H[2], H[3], 1)
		homeBody1:SetText(Body1Text())
		homeBody1:SetTextColor(B[1], B[2], B[3], 1)
		homeBody2:SetText(Body2Text())
		homeBody2:SetTextColor(B[1], B[2], B[3], 1)
		homeDedication:SetTextColor(H[1], H[2], H[3], 1)
		BuildOpenButton()
	end

	panel:SetScript("OnShow", function()
		-- Blizzard's ScrollFrame does not reset to the top on its own -
		-- without this, reopening the panel could land mid-scroll.
		scrollFrame:SetVerticalScroll(0)
		-- scrollChild's declared size (340x700, a generous guess from when
		-- this held a full page of checkboxes/sliders) is now far taller
		-- than this short splash actually needs, which is exactly what was
		-- forcing the scrollbar to show even though nothing needs scrolling -
		-- WoW sizes the scroll range off the declared height, not the real
		-- content extent. Sized here (once real content exists to measure)
		-- to the splash's actual bottom instead.
		C_Timer.After(0, function()
			-- Width too, not just height - scrollChild's own declared width
			-- (340px) is also what the ScrollFrame clips to, so content
			-- centered on the wider real panel (see homeIcon's anchor above)
			-- would otherwise sit partly outside scrollChild's own clip
			-- region and get cut off.
			local panelWidth = panel:GetWidth()
			if panelWidth and panelWidth > 0 then
				scrollChild:SetWidth(panelWidth)
			end
			local top = scrollChild:GetTop()
			local bottom = homeDedication:GetBottom()
			if top and bottom then
				scrollChild:SetHeight(math.max(top - bottom + 24, 1))
			end
		end)
	end)

	if Settings and Settings.RegisterCanvasLayoutCategory then
		local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name, panel.name)
		Settings.RegisterAddOnCategory(category)
		panel.settingsCategoryID = category:GetID()
	elseif InterfaceOptions_AddCategory then
		InterfaceOptions_AddCategory(panel)
	end

	optionsPanel = panel
end

--------------------------------------------------------------------------------
-- Standalone floating window: the PRIMARY way into settings now, matching
-- Xal's Xpedited Routes' SettingsPanel.lua BuildStandaloneWindow exactly
-- (the confirmed reference - branded background/border/centered title/close
-- button/full-width divider, UISpecialFrames so Escape closes it). The
-- native Esc -> Options list entry stays too, as a secondary path - same
-- split as every other addon per project_addon_settings_pattern.
--
-- This REUSES the exact same `optionsPanel` frame built above by reparenting
-- it into this window's content area, rather than rebuilding its controls a
-- second time. Every widget inside it is positioned relative to that panel's
-- OWN frame, so moving the frame doesn't disturb anything inside it. When the
-- player later opens the native Esc -> Options entry, Blizzard's Settings
-- system re-parents the panel back into its own canvas automatically the way
-- it always does for any RegisterCanvasLayoutCategory panel - nothing here
-- needs to undo the reparenting itself.
--------------------------------------------------------------------------------
local standaloneFrame
local pendingStartSection -- which sidebar page the next build opens on (a skin change reopens on Skin)

local function BuildStandaloneOptionsWindow()
	if standaloneFrame then return standaloneFrame end
	local Brand = XQC.BrandStyle
	-- Width = left margin(14) + sidebar(132) + gap-to-divider(10) +
	-- divider(2) + gap-to-content(12) + content(540) + right margin(14).
	-- Widened from 480 to 540 (2026-08-11) - the tight fit was forcing
	-- individual widgets (the Font Size slider's Low label) right up against
	-- the scroll area's clip edge instead of leaving real breathing room.
	local FW, FH = 724, 820

	local f = CreateFrame("Frame", "XalsQuestCompassStandaloneOptions", UIParent, "BackdropTemplate")
	tinsert(UISpecialFrames, "XalsQuestCompassStandaloneOptions")
	f:SetSize(FW, FH)
	-- Default offset from true dead-center, not (0,0) - a plain CENTER
	-- default is exactly where other addons' windows tend to land too
	-- (confirmed 2026-08-13: this window was caught stacked directly on top
	-- of Roster Roundup's Guild Roster). Only used the FIRST time this opens
	-- though - once dragged, its real position is remembered permanently
	-- (XalsQuestCompassDB.optionsWindowPoint), same as every mature addon's
	-- window (ElvUI, Zygor, etc.) - a collision can only ever happen once
	-- before the player moves it and it's fixed for good.
	-- This window is 724x820 - too large for a small offset from CENTER to
	-- meaningfully separate it from another addon's similarly large window
	-- (confirmed 2026-08-13: it was still overlapping Craft Courier's
	-- 840x700 Options canvas with only ~170px of offset between them).
	-- Anchors to a screen CORNER instead - genuine separation regardless of
	-- window size, not offset math these dimensions defeat.
	local savedPoint = XalsQuestCompassDB.optionsWindowPoint
	if savedPoint then
		f:SetPoint(savedPoint[1], UIParent, savedPoint[2], savedPoint[3], savedPoint[4])
	else
		f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 40, -40)
	end
	f:SetFrameStrata("DIALOG")
	-- Raises itself above other frames sharing this strata the instant it's
	-- shown/clicked - the real, standard Blizzard API every established
	-- addon (confirmed against Zygor's own windows) uses for this.
	f:SetToplevel(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relPoint, x, y = self:GetPoint()
		XalsQuestCompassDB.optionsWindowPoint = { point, relPoint, x, y }
	end)
	f:SetClampedToScreen(true)

	-- No swirl background image on the menu anymore (2026-09-02 rebrand,
	-- same treatment as Xpedited Routes' standalone settings window) - just
	-- the flat indigo Brand.BG color on its own.
	Brand.ApplyBackground(f)
	-- Inset 1 (flush against the true outer edge) - confirmed 2026-09-20 as
	-- this standalone window's outer border position, distinct from a
	-- panel/card edge within a page (inset 0/default 6).
	Brand.DrawBorder(f, 1)
	-- Roughly centered between the top border (~8px) and the header divider
	-- (now 80px) - best estimate accounting for the title+shadow's visual
	-- height, not a precise measurement, may need a small nudge once seen live.
	Brand.Title(f, "Xal's Quest Compass", 40, "TOP", f, "TOP", 0, -20)

	-- Header is title + close button ONLY, matching Routes' actual standalone
	-- window exactly - no other controls up there. Plain text link, not a
	-- bordered X - text-link buttons are the addon-wide default now (see
	-- Xal's Reins), bordered stays only for the rare single prominent CTA.
	local closeBtn = Brand.MakeButton(f, "Close", 66, 24, function() f:Hide() end)
	PixelUtil.SetPoint(closeBtn, "TOPRIGHT", f, "TOPRIGHT", -Brand.SAFE_MARGIN, -Brand.SAFE_MARGIN)
	-- Pushed down from 66 to 80 - the bigger title + stronger shadow (32pt,
	-- 4px offset) was reaching far enough down to visually cut into the
	-- divider at the old position. This is THE one header divider directly
	-- under the window's title, so it uses DrawHeaderDivider (HEADER_COLOR)
	-- rather than the plain DrawDivider every other divider in this window
	-- uses (DIVIDER_COLOR) - confirmed 2026-09-20 as its own distinct color.
	Brand.DrawHeaderDivider(f, Brand.SAFE_MARGIN, 80, FW - Brand.SAFE_MARGIN * 2)

	-- STEP 2: sidebar shell - section buttons + vertical divider, matching
	-- Routes' sidebar exactly (132px sidebar, 116px buttons, 8px side pad,
	-- -4 gap between buttons, vDivider 10px off the sidebar's right edge).
	-- Buttons don't do anything yet - content comes one section at a time.
	-- Back to sitting right below the header divider (80) - this frame's
	-- own position also defines vDivider's top via the anchor below, so
	-- moving IT down was what shortened/dragged the vertical divider last
	-- time. The actual button buffer is added on the buttons themselves
	-- further down, not here.
	local sidebar = CreateFrame("Frame", nil, f)
	sidebar:SetPoint("TOPLEFT", f, "TOPLEFT", Brand.SAFE_MARGIN, -88)
	sidebar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", Brand.SAFE_MARGIN, Brand.SAFE_MARGIN)
	sidebar:SetWidth(132)

	local vDivider = Brand.VBar(f, 10)
	vDivider:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 4, 0)
	vDivider:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMRIGHT", 4, 0)

	-- The raised content panel (its fill shows a skin's separate panel color),
	-- with room under it for the footer line.
	local contentBg = CreateFrame("Frame", nil, f)
	-- Stone/scroll start the panel lower, so its glow clears the header divider.
	contentBg:SetPoint("TOPLEFT", vDivider, "TOPRIGHT", 8, -Brand.StyleLayout().panelDrop)
	contentBg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -Brand.SAFE_MARGIN - 2, Brand.SAFE_MARGIN + 22)
	local panelFill = f:CreateTexture(nil, "BACKGROUND", nil, 2)
	panelFill:SetAllPoints(contentBg)
	panelFill:SetColorTexture(Brand.PANEL_COLOR[1], Brand.PANEL_COLOR[2], Brand.PANEL_COLOR[3], 1)
	Brand.Rim(f, "inner", contentBg, 6)

	local contentArea = CreateFrame("Frame", nil, f)
	contentArea:SetPoint("TOPLEFT", contentBg, "TOPLEFT", 8, -10)
	contentArea:SetPoint("BOTTOMRIGHT", contentBg, "BOTTOMRIGHT", -6, 8)

	----------------------------------------------------------------	-- Home panel - icon-anchored hero moment into detail, not a flat
	-- stacked paragraph block. Icon centered at top, a bold pull-quote
	-- lead line, a short decorative rule, then centered body copy with
	-- key phrases highlighted in accent gold inline.
	----------------------------------------------------------------
	local ACCENT_HEX = string.format("ff%02x%02x%02x",
		Brand.HEADER_COLOR[1] * 255, Brand.HEADER_COLOR[2] * 255, Brand.HEADER_COLOR[3] * 255)
	local function Highlight(text) return "|c" .. ACCENT_HEX .. text .. "|r" end
	-- WoW's own epic-item purple - a one-off accent just for Jo's name in the
	-- dedication, not a general brand color.
	local function PurpleHighlight(text) return "|cffa335ee" .. text .. "|r" end

	local homePanel = CreateFrame("Frame", nil, contentArea)
	homePanel:SetAllPoints(contentArea)

	local BODY_WIDTH = 360 -- narrower than the full content area, centered

	local homeIcon = homePanel:CreateTexture(nil, "ARTWORK")
	homeIcon:SetSize(140, 140)
	homeIcon:SetPoint("TOP", homePanel, "TOP", 0, -6)
	homeIcon:SetTexture("Interface\\AddOns\\" .. ADDON_NAME .. "\\Icon.png")

	local homeLead = Brand.FS(homePanel, "Thanks for using Xal's Quest Compass.", Brand.TITLE_FONT_PATH, 23, "",
		Brand.HEADER_COLOR[1], Brand.HEADER_COLOR[2], Brand.HEADER_COLOR[3])
	homeLead:SetPoint("TOP", homeIcon, "BOTTOM", 0, -14)
	homeLead:SetWidth(BODY_WIDTH)
	homeLead:SetJustifyH("CENTER")
	homeLead:SetWordWrap(true)

	local homeRule = Brand.DrawDivider(homePanel, 0, 0, 120)
	homeRule:ClearAllPoints()
	homeRule:SetPoint("TOP", homeLead, "BOTTOM", 0, -12)

	local homeBody1 = Brand.FS(homePanel,
		"Quests pile up complete in your log and it's easy to lose track of which ones are actually ready to hand in. I built this addon to fix exactly that - a clean list of what's ready, sorted by distance, with one click to "
			.. Highlight("navigate") .. " and one click to " .. Highlight("track") .. ".",
		Brand.BODY_FONT_PATH, 15, "",
		Brand.BODY_COLOR[1], Brand.BODY_COLOR[2], Brand.BODY_COLOR[3])
	homeBody1:SetPoint("TOP", homeRule, "BOTTOM", 0, -18)
	homeBody1:SetWidth(BODY_WIDTH)
	homeBody1:SetJustifyH("CENTER")
	homeBody1:SetWordWrap(true)

	local homeBody2 = Brand.FS(homePanel,
		Highlight("Route All") .. " takes it further: one button plans a route through everything you're ready to turn in and walks you through it, stop by stop.",
		Brand.BODY_FONT_PATH, 15, "",
		Brand.BODY_COLOR[1], Brand.BODY_COLOR[2], Brand.BODY_COLOR[3])
	homeBody2:SetPoint("TOP", homeBody1, "BOTTOM", 0, -14)
	homeBody2:SetWidth(BODY_WIDTH)
	homeBody2:SetJustifyH("CENTER")
	homeBody2:SetWordWrap(true)

	local homeBody3 = Brand.FS(homePanel,
		"Everything else in this window is where you make it yours.",
		Brand.BODY_FONT_PATH, 15, "",
		Brand.BODY_COLOR[1], Brand.BODY_COLOR[2], Brand.BODY_COLOR[3])
	homeBody3:SetPoint("TOP", homeBody2, "BOTTOM", 0, -14)
	homeBody3:SetWidth(BODY_WIDTH)
	homeBody3:SetJustifyH("CENTER")
	homeBody3:SetWordWrap(true)

	-- Dropped to the bottom of the panel, separate from the body-paragraph
	-- chain above, and styled to stand out (accent gold, not the flat body
	-- gray) so it reads as a distinct, noticeable callout, not just another
	-- paragraph in the stack.
	local homeDedication = Brand.FS(homePanel,
		"This one's for " .. PurpleHighlight('"Jo"')
			.. " \194\183 my go-to traveling companion, dungeons and everything else. \"Oops, dang it, didn't turn that in\" one too many times, so I built this to help you out in-game the way you make my adventuring a whole lot more pleasant.\nHere you go, friend.",
		"Fonts\\FRIZQT__.TTF", 13, "", Brand.HEADER_COLOR[1], Brand.HEADER_COLOR[2], Brand.HEADER_COLOR[3])
	homeDedication:SetPoint("BOTTOM", homePanel, "BOTTOM", 0, 22)
	homeDedication:SetWidth(BODY_WIDTH)
	homeDedication:SetJustifyH("CENTER")
	homeDedication:SetWordWrap(true)

	----------------------------------------------------------------
	-- Behavior panel - each setting is its own card: Morpheus header, a
	-- divider under it, a brief description, then the checkbox line. Not a
	-- flat checkbox-plus-long-label list.
	----------------------------------------------------------------
	local behaviorPanel = CreateFrame("Frame", nil, contentArea)
	behaviorPanel:SetAllPoints(contentArea)
	behaviorPanel:Hide()

	-- Every setting sits on its own raised card. The card is drawn behind the
	-- setting's own pieces, and sized once the page has actually been laid out:
	-- from just above its header to just above the next card's header.
	local pageCards = {}
	local function AddCard(parent, header)
		local box = CreateFrame("Frame", nil, parent)
		local fill = parent:CreateTexture(nil, "BACKGROUND")
		fill:SetAllPoints(box)
		fill:SetColorTexture(CardColor())
		Brand.Rim(parent, "tile", box, 4, 16)
		pageCards[parent] = pageCards[parent] or {}
		table.insert(pageCards[parent], { box = box, header = header })
	end

	-- lastRegion is the lowest control on the page. Also sets the page height.
	local function LayoutCards(parent, lastRegion)
		local top, bottom = parent:GetTop(), lastRegion:GetBottom()
		local list = pageCards[parent]
		if not list or not top or not bottom then return end
		for i, card in ipairs(list) do
			local head = card.header:GetTop()
			local nextCard = list[i + 1]
			local nextHead = nextCard and nextCard.header:GetTop()
			if head then
				local y1 = top - head - 12
				local y2 = nextHead and (top - nextHead - 22) or (top - bottom + 18)
				card.box:ClearAllPoints()
				card.box:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, -y1)
				card.box:SetPoint("BOTTOMRIGHT", parent, "TOPRIGHT", -6, -y2)
			end
		end
		parent:SetHeight(math.max(top - bottom + 30, 1))
	end

	-- Shared card head (header, divider, description) - the part
	-- that's identical no matter what kind of control the card ends with.
	-- Returns the description FontString so the caller anchors whatever
	-- control fits (checkbox, dropdown, slider) below it.
	local function AddCardHeader(parent, anchorTo, gap, name, description, xOffset)
		local header = Brand.FS(parent, name, Brand.TITLE_FONT_PATH, 19, "",
			Brand.HEADER_COLOR[1], Brand.HEADER_COLOR[2], Brand.HEADER_COLOR[3])
		if not Brand.IS_LIGHT then
			header:SetShadowOffset(2, -2)
			header:SetShadowColor(0, 0, 0, 1)
		end
		if anchorTo then
			header:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", xOffset or 0, gap)
		else
			-- gap doubles as the top-of-page buffer for a page's first card.
			header:SetPoint("TOPLEFT", parent, "TOPLEFT", CARD_LEFT_MARGIN, gap - Brand.StyleLayout().topPad)
		end
		AddCard(parent, header)

		local cardGap = Brand.StyleLayout().cardGap -- room for the taller stone/scroll dividers
		local divider = CreateDivider(parent)
		divider:SetPoint("TOPLEFT", header, "BOTTOMLEFT", -4, -4 - cardGap)
		divider:SetPoint("RIGHT", parent, "RIGHT", -20, 0)

		local desc = Brand.FS(parent, description, Brand.BODY_FONT_PATH, PANEL_DESC_FONT_SIZE, "",
			Brand.DESC_COLOR[1], Brand.DESC_COLOR[2], Brand.DESC_COLOR[3])
		desc:SetPoint("TOPLEFT", divider, "BOTTOMLEFT", 4, -8 - cardGap)
		desc:SetPoint("RIGHT", parent, "RIGHT", -24, 0)
		desc:SetJustifyH("LEFT")
		desc:SetWordWrap(true)

		return desc
	end
	-- Checkbox-ending card (Behavior/Automation) - built on AddCardHeader.
	-- Returns {checkbox, bottomAnchor} so the caller can chain the next
	-- card off bottomAnchor.
	local function AddSettingCard(parent, anchorTo, gap, name, description, isChecked, onClick)
		local desc = AddCardHeader(parent, anchorTo, gap, name, description)

		local cb = Brand.MakeCheckbox(parent, 22)
		cb:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -12)
		local label = parent:CreateFontString(nil, "OVERLAY")
		label:SetFont(Brand.BODY_FONT_PATH, PANEL_LABEL_FONT_SIZE, "")
		label:SetTextColor(Brand.TEXT_COLOR[1], Brand.TEXT_COLOR[2], Brand.TEXT_COLOR[3])
		label:SetPoint("LEFT", cb, "RIGHT", 6, 0)
		label:SetText("Enabled")
		cb:SetChecked(isChecked)
		cb.OnToggle = onClick

		return cb, cb
	end

	-- Wraps a content-building region in a scrollable area with a custom
	-- thin scrollbar in the addon's own flat brand style - a native Slider
	-- drives the actual scroll position (reliable drag physics for free),
	-- restyled to a thin accent-gold thumb instead of Blizzard's default
	-- slider art. NOT Blizzard's default arrow-button scrollbar (explicitly
	-- disliked) and NOT an attempt to reuse the character-select screen's
	-- scrollbar, which is rendered by the separate pre-login Glue UI and
	-- isn't reachable from an in-game addon at all. Auto-hides when content
	-- fits without scrolling. Returns the scrollChild to build content into,
	-- and an UpdateScrollRange() function to call once content is built (and
	-- sized) so the scrollbar knows whether it's actually needed. Defined
	-- here (before ANY panel is built) so every section can use it, not
	-- just whichever one happened to need it first - a card added later to
	-- a panel that was never wrapped in this is exactly what overflowed
	-- Behavior's footer buffer (caught 2026-08-11).
	local function CreateScrollableSection(parent)
		local scrollFrame = CreateFrame("ScrollFrame", nil, parent)
		scrollFrame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
		scrollFrame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -18, 0)

		-- Derived from the panel's own real width (minus the 18px just
		-- reserved for the scrollbar track above), not a hardcoded guess -
		-- a hardcoded content width previously drifted wider than the actual
		-- viewport (540 vs. the real ~508px available), which silently
		-- clipped anything word-wrapped near the right edge (caught
		-- 2026-08-11: "Text Shadow"'s description cut "swatch" mid-word).
		local contentWidth = parent:GetWidth() - 18

		local scrollChild = CreateFrame("Frame", nil, scrollFrame)
		scrollChild:SetSize(contentWidth, 1)
		scrollFrame:SetScrollChild(scrollChild)

		local track = CreateFrame("Frame", nil, parent, "BackdropTemplate")
		track:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
		track:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
		track:SetWidth(8)
		track:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8" })
		track:SetBackdropColor(Brand.TRACK_COLOR[1], Brand.TRACK_COLOR[2], Brand.TRACK_COLOR[3], Brand.TRACK_COLOR[4])
		track:Hide()

		local thumbSlider = CreateFrame("Slider", nil, track)
		thumbSlider:SetOrientation("VERTICAL")
		thumbSlider:SetPoint("TOP", track, "TOP", 0, 0)
		thumbSlider:SetPoint("BOTTOM", track, "BOTTOM", 0, 0)
		thumbSlider:SetWidth(8)
		thumbSlider:SetThumbTexture("Interface\\Buttons\\WHITE8x8")
		local thumbTex = thumbSlider:GetThumbTexture()
		thumbTex:SetVertexColor(Brand.HEADER_COLOR[1], Brand.HEADER_COLOR[2], Brand.HEADER_COLOR[3], 1)
		thumbTex:SetWidth(8)
		Brand.StyleScrollbar(track, thumbSlider) -- stone/scroll: a thin glowing line instead
		local minThumb = Brand.IsStyled() and 40 or 20

		local suppressCallback = false
		thumbSlider:SetScript("OnValueChanged", function(self, value)
			if suppressCallback then return end
			scrollFrame:SetVerticalScroll(value)
		end)

		scrollFrame:EnableMouseWheel(true)
		scrollFrame:SetScript("OnMouseWheel", function(self, delta)
			thumbSlider:SetValue(thumbSlider:GetValue() - delta * 40)
		end)

		local function UpdateScrollRange()
			local visibleHeight = scrollFrame:GetHeight()
			local contentHeight = scrollChild:GetHeight()
			local maxScroll = math.max(0, contentHeight - visibleHeight)
			suppressCallback = true
			thumbSlider:SetMinMaxValues(0, maxScroll)
			thumbSlider:SetValue(0)
			suppressCallback = false
			scrollFrame:SetVerticalScroll(0)
			if maxScroll > 0 then
				track:Show()
				local ratio = math.min(1, visibleHeight / contentHeight)
				thumbTex:SetHeight(math.max(minThumb, visibleHeight * ratio))
			else
				track:Hide()
			end
		end

		return scrollChild, UpdateScrollRange
	end

	-- Behavior now has 5 cards - outgrew the visible area the moment Fade
	-- When Empty was added, so it's wrapped in the same scrollable pattern
	-- Font already uses (caught live 2026-08-11: the 5th card ran straight
	-- into the footer buffer with no scrollbar to catch it).
	local behaviorScrollChild, UpdateBehaviorScroll = CreateScrollableSection(behaviorPanel)

	local openWindowBtn = Brand.MakeButton(behaviorScrollChild, "Open Window", 140, 24, function()
		if QTT then
			QTT:Show()
		else
			print("|cffff4444Xal's Quest Compass:|r the window didn't initialize. Try /reload.")
		end
	end)
	-- Every card below chains its x-position off this button, so it needs
	-- the same CARD_LEFT_MARGIN baseline AddCardHeader uses - leaving it at
	-- x=0 cut the left edge off every single card's text underneath it
	-- (caught 2026-08-11 via screenshot: "pens the window..." missing its
	-- leading "O", etc.).
	openWindowBtn:SetPoint("TOPLEFT", behaviorScrollChild, "TOPLEFT", CARD_LEFT_MARGIN, -4)

	local CARD_GAP = -42

	local autoShowCB, anchor1 = AddSettingCard(behaviorScrollChild, openWindowBtn, CARD_GAP,
		"Auto-Show", "Opens the window automatically the moment a quest becomes ready.",
		XalsQuestCompassDB.autoShow,
		function(self) XalsQuestCompassDB.autoShow = self:GetChecked() and true or false end)

	local autoNavCB, anchor2 = AddSettingCard(behaviorScrollChild, anchor1, CARD_GAP,
		"Auto-Navigate", "Points the arrow at the nearest turn-in when nothing else is selected.",
		XalsQuestCompassDB.autoNavigateNearest,
		function(self) XalsQuestCompassDB.autoNavigateNearest = self:GetChecked() and true or false end)

	local arrowCB, arrowAnchor = AddSettingCard(behaviorScrollChild, anchor2, CARD_GAP,
		"Compass Arrow", "Navigate shows the Quest Compass arrow: it circles the owl to point the way, with the yards and the quest underneath, and your walk is drawn on the world map and minimap. Drag the arrow to move it. Needs the Shortest Path Forever addon to plan the walk.",
		XalsQuestCompassDB.compassArrow,
		function(self)
			XalsQuestCompassDB.compassArrow = self:GetChecked() and true or false
			if not XalsQuestCompassDB.compassArrow and XQC.Arrow.IsActive() then
				StopNavigating()
				RefreshList()
			end
		end)

	-- Path Style: each choice shows what it looks like; clicking the picture or
	-- its button picks it.
	local pathDesc = AddCardHeader(behaviorScrollChild, arrowAnchor, CARD_GAP,
		"Path Style", "How the compass arrow's walk is drawn on the world map and minimap.")
	local pathButtons = {}
	local function ShowPathStyle()
		for style, button in pairs(pathButtons) do
			button:SetSelected(XalsQuestCompassDB.pathStyle == style)
		end
	end
	local function AddPathChoice(style, label, point, relativeTo, relativePoint, x, y)
		local function Pick()
			XalsQuestCompassDB.pathStyle = style
			ShowPathStyle()
		end
		local picture = CreateFrame("Button", nil, behaviorScrollChild)
		picture:SetSize(150, 56)
		picture:SetPoint(point, relativeTo, relativePoint, x, y)
		picture:SetScript("OnClick", Pick)
		local ground = picture:CreateTexture(nil, "BACKGROUND")
		ground:SetAllPoints()
		ground:SetColorTexture(0.20, 0.25, 0.19, 1) -- map-like ground, so the colors read as they will
		XQC.Arrow.PreviewPath(picture, style)
		local button = Brand.MakeButton(behaviorScrollChild, label, 150, 24, Pick)
		button:SetPoint("TOPLEFT", picture, "BOTTOMLEFT", 0, -6)
		pathButtons[style] = button
		return picture, button
	end
	local linePicture, lineButton = AddPathChoice("line", "Line", "TOPLEFT", pathDesc, "BOTTOMLEFT", 0, -12)
	AddPathChoice("dots", "Dots", "TOPLEFT", linePicture, "TOPRIGHT", 14, 0)
	ShowPathStyle()

	local tomtomCB, tomtomAnchor = AddSettingCard(behaviorScrollChild, lineButton, CARD_GAP,
		"TomTom", "Navigate sends the waypoint to TomTom whenever TomTom is installed. Turn this off to use the compass arrow instead.",
		XalsQuestCompassDB.useTomTom,
		function(self) XalsQuestCompassDB.useTomTom = self:GetChecked() and true or false end)

	local zoneOnlyCB, anchor3 = AddSettingCard(behaviorScrollChild, tomtomAnchor, CARD_GAP,
		"Zone Filter", "Only shows quests ready to turn in within your current zone.",
		XalsQuestCompassDB.currentZoneOnly,
		function(self)
			XalsQuestCompassDB.currentZoneOnly = self:GetChecked() and true or false
			if QTT and QTT.zoneSwitch then QTT.zoneSwitch:SetChecked(XalsQuestCompassDB.currentZoneOnly) end
			RefreshList()
		end)

	local minimapCB, anchor4 = AddSettingCard(behaviorScrollChild, anchor3, CARD_GAP,
		"Minimap Button", "Shows the clickable icon on your minimap.",
		not (XalsQuestCompassDB.minimap and XalsQuestCompassDB.minimap.hide),
		function(self)
			if XQC.MinimapButton and XQC.MinimapButton.SetShown then
				XQC.MinimapButton:SetShown(self:GetChecked())
			end
		end)

	local fadeCB, anchor5 = AddSettingCard(behaviorScrollChild, anchor4, CARD_GAP,
		"Fade When Empty", "Makes the window fully invisible and click-through whenever nothing's ready to turn in, instead of sitting there empty. Snaps back the instant a quest becomes ready.",
		XalsQuestCompassDB.fadeWhenEmpty,
		function(self)
			XalsQuestCompassDB.fadeWhenEmpty = self:GetChecked() and true or false
			RefreshList()
		end)

	behaviorPanel:SetScript("OnShow", function()
		autoShowCB:SetChecked(XalsQuestCompassDB.autoShow)
		autoNavCB:SetChecked(XalsQuestCompassDB.autoNavigateNearest)
		arrowCB:SetChecked(XalsQuestCompassDB.compassArrow)
		ShowPathStyle()
		tomtomCB:SetChecked(XalsQuestCompassDB.useTomTom)
		zoneOnlyCB:SetChecked(XalsQuestCompassDB.currentZoneOnly)
		minimapCB:SetChecked(not (XalsQuestCompassDB.minimap and XalsQuestCompassDB.minimap.hide))
		fadeCB:SetChecked(XalsQuestCompassDB.fadeWhenEmpty)
		C_Timer.After(0, function()
			LayoutCards(behaviorScrollChild, fadeCB)
			UpdateBehaviorScroll()
		end)
	end)

	----------------------------------------------------------------
	-- Automation panel - every safety guarantee stated explicitly and
	-- completely in each card's own description, not summarized away or
	-- left to a shared footnote, so there's no way to misread what either
	-- toggle will or won't do. Both automation cards independently restate
	-- the Shift-to-pause behavior for the same reason.
	----------------------------------------------------------------
	local automationPanel = CreateFrame("Frame", nil, contentArea)
	automationPanel:SetAllPoints(contentArea)
	automationPanel:Hide()

	local autoScrollChild, UpdateAutoScroll = CreateScrollableSection(automationPanel)

	local autoTurnInCB, autoTurnInAnchor = AddSettingCard(autoScrollChild, nil, -16,
		"Auto Turn-In",
		"Completes quests automatically, but only when there's nothing to choose - any quest with more than one reward option, or one that costs you money, is always left for you to finish yourself. Hold Shift at any time to pause it instantly.",
		XalsQuestCompassDB.autoTurnIn,
		function(self) XalsQuestCompassDB.autoTurnIn = self:GetChecked() and true or false end)

	local autoAcceptCB, autoAcceptAnchor = AddSettingCard(autoScrollChild, autoTurnInAnchor, CARD_GAP,
		"Auto Accept",
		"Accepts new quests from NPCs automatically. Escort, item-start, and PvP-flagged quests are always skipped and left for you, since they need special handling. Hold Shift at any time to pause it instantly.",
		XalsQuestCompassDB.autoAccept,
		function(self) XalsQuestCompassDB.autoAccept = self:GetChecked() and true or false end)

	local readySoundCB = AddSettingCard(autoScrollChild, autoAcceptAnchor, CARD_GAP,
		"Ready Sound",
		"Plays a short chime the moment a quest becomes ready to turn in.",
		XalsQuestCompassDB.readySound,
		function(self) XalsQuestCompassDB.readySound = self:GetChecked() and true or false end)

	automationPanel:SetScript("OnShow", function()
		autoTurnInCB:SetChecked(XalsQuestCompassDB.autoTurnIn)
		autoAcceptCB:SetChecked(XalsQuestCompassDB.autoAccept)
		readySoundCB:SetChecked(XalsQuestCompassDB.readySound)
		C_Timer.After(0, function()
			LayoutCards(autoScrollChild, readySoundCB)
			UpdateAutoScroll()
		end)
	end)

	-- Opens Blizzard's color picker with a live-preview callback. Modern
	-- Retail API confirmed as SetupColorPickerAndShow; falls back to the
	-- older .func/.previousValues pattern (confirmed still correct as of
	-- pre-SetupColorPickerAndShow clients) for Classic, where the modern
	-- method may not exist - same defensive dual-path shape as the rest of
	-- this addon's Retail/Classic compat layer.
	local function OpenColorPicker(r, g, b, onChange)
		if ColorPickerFrame.SetupColorPickerAndShow then
			ColorPickerFrame:SetupColorPickerAndShow({
				r = r, g = g, b = b,
				swatchFunc = function()
					onChange(ColorPickerFrame:GetColorRGB())
				end,
				cancelFunc = function(previousValues)
					if previousValues then
						onChange(previousValues.r, previousValues.g, previousValues.b)
					end
				end,
			})
		else
			ColorPickerFrame.hasOpacity = false
			ColorPickerFrame.previousValues = { r, g, b }
			ColorPickerFrame.func = function()
				onChange(ColorPickerFrame:GetColorRGB())
			end
			ColorPickerFrame.cancelFunc = function(prev)
				if prev then onChange(prev[1], prev[2], prev[3]) end
			end
			ColorPickerFrame:SetColorRGB(r, g, b)
			ColorPickerFrame:Hide()
			ColorPickerFrame:Show()
		end
	end

	-- A small swatch button showing the current color; click opens the
	-- picker. dbColorTable is the actual {r,g,b} table in XalsQuestCompassDB
	-- - mutated in place so callers don't need to re-fetch it.
	local function AddColorSwatch(parent, anchorTo, dbColorTable, onPicked)
		-- Stone/scroll: the color set in a square or diamond frame. Bubble: the
		-- bordered square built below.
		local swatch = Brand.MakeSwatch(parent)
		local PaintSwatch
		if swatch then
			PaintSwatch = function(r, g, b) swatch:SetColor(r, g, b) end
		else
			swatch = CreateFrame("Button", nil, parent)
			PixelUtil.SetSize(swatch, 24, 24)

			local fill = swatch:CreateTexture(nil, "BACKGROUND")
			fill:SetAllPoints()
			PaintSwatch = function(r, g, b) fill:SetColorTexture(r, g, b, 1) end

			-- Hand-drawn border, same technique as Brand.MakeButton/Brand.DrawBorder -
			-- SetBackdrop's 1px edgeFile is the same "renders incomplete/asymmetric
			-- at non-integer UI scale" bug already fixed for buttons; this swatch
			-- never got that fix.
			local thick = Brand.LINE_THICKNESS
			local top = swatch:CreateTexture(nil, "ARTWORK")
			PixelUtil.SetPoint(top, "TOPLEFT", swatch, "TOPLEFT", 0, 0)
			PixelUtil.SetPoint(top, "TOPRIGHT", swatch, "TOPRIGHT", 0, 0)
			PixelUtil.SetHeight(top, thick)
			top:SetColorTexture(Brand.DIVIDER_COLOR[1], Brand.DIVIDER_COLOR[2], Brand.DIVIDER_COLOR[3], 1)

			local bottom = swatch:CreateTexture(nil, "ARTWORK")
			PixelUtil.SetPoint(bottom, "BOTTOMLEFT", swatch, "BOTTOMLEFT", 0, 0)
			PixelUtil.SetPoint(bottom, "BOTTOMRIGHT", swatch, "BOTTOMRIGHT", 0, 0)
			PixelUtil.SetHeight(bottom, thick)
			bottom:SetColorTexture(Brand.DIVIDER_COLOR[1], Brand.DIVIDER_COLOR[2], Brand.DIVIDER_COLOR[3], 1)

			local left = swatch:CreateTexture(nil, "ARTWORK")
			PixelUtil.SetPoint(left, "TOPLEFT", swatch, "TOPLEFT", 0, 0)
			PixelUtil.SetPoint(left, "BOTTOMLEFT", swatch, "BOTTOMLEFT", 0, 0)
			PixelUtil.SetWidth(left, thick)
			left:SetColorTexture(Brand.DIVIDER_COLOR[1], Brand.DIVIDER_COLOR[2], Brand.DIVIDER_COLOR[3], 1)

			local right = swatch:CreateTexture(nil, "ARTWORK")
			PixelUtil.SetPoint(right, "TOPRIGHT", swatch, "TOPRIGHT", 0, 0)
			PixelUtil.SetPoint(right, "BOTTOMRIGHT", swatch, "BOTTOMRIGHT", 0, 0)
			PixelUtil.SetWidth(right, thick)
			right:SetColorTexture(Brand.DIVIDER_COLOR[1], Brand.DIVIDER_COLOR[2], Brand.DIVIDER_COLOR[3], 1)
		end
		-- Below the checkbox, not beside it - beside it collided with the
		-- checkbox's own label text (labels run well past the checkbox's
		-- narrow clickable box), which was breaking the swatch's border.
		swatch:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", 4, -10)
		PaintSwatch(dbColorTable[1], dbColorTable[2], dbColorTable[3])

		swatch:SetScript("OnClick", function()
			OpenColorPicker(dbColorTable[1], dbColorTable[2], dbColorTable[3], function(r, g, b)
				dbColorTable[1], dbColorTable[2], dbColorTable[3] = r, g, b
				PaintSwatch(r, g, b)
				if onPicked then onPicked() end
			end)
		end)

		-- The swatch alone doesn't explain itself - a plain colored square
		-- with no label reads as decoration, not a control (caught
		-- 2026-08-13 via screenshot).
		local swatchLabel = parent:CreateFontString(nil, "OVERLAY")
		swatchLabel:SetFont(Brand.BODY_FONT_PATH, PANEL_LABEL_FONT_SIZE, "")
		swatchLabel:SetTextColor(Brand.BODY_COLOR[1], Brand.BODY_COLOR[2], Brand.BODY_COLOR[3])
		swatchLabel:SetPoint("LEFT", swatch, "RIGHT", 8, 0)
		swatchLabel:SetText("Current color - click to change")

		return swatch
	end

	----------------------------------------------------------------
	-- Font panel - same card head (header/shadow/divider/description) as
	-- the checkbox sections, but the control at the bottom is whatever
	-- actually fits the setting: dropdown, slider, or checkbox.
	----------------------------------------------------------------
	local fontPanel = CreateFrame("Frame", nil, contentArea)
	fontPanel:SetAllPoints(contentArea)
	fontPanel:Hide()

	-- Font has enough cards (5, two with color swatches) to run past the
	-- visible area, so its content is built into a scrollChild instead of
	-- directly into fontPanel. The other sections fit without scrolling for
	-- now and are left as plain frames - this pattern is here for reuse the
	-- moment any of them grow past their own space too.
	local fontScrollChild, UpdateFontScroll = CreateScrollableSection(fontPanel)

	-- Card 1: Font (dropdown)
	local fontDesc = AddCardHeader(fontScrollChild, nil, -16, "Font", "Choose the typeface used throughout the quest window.")
	local fontDropdown = Brand.MakeDropdown(fontScrollChild, 190)
	fontDropdown:SetPoint("TOPLEFT", fontDesc, "BOTTOMLEFT", 0, -8)
	fontDropdown:SetOptions(FONT_OPTIONS)
	local function RefreshFontDropdownText()
		fontDropdown:SetValue(XalsQuestCompassDB.fontKey)
	end
	RefreshFontDropdownText()
	fontDropdown.OnSelect = function(key)
		XalsQuestCompassDB.fontKey = key
		RefreshFontDropdownText()
		ApplyFontSettings()
	end

	-- Card 2: Font Outline (dropdown)
	local outlineDesc = AddCardHeader(fontScrollChild, fontDropdown, CARD_GAP, "Font Outline", "Choose how the text is outlined, for readability against busy backgrounds.")
	local outlineDropdown = Brand.MakeDropdown(fontScrollChild, 190)
	outlineDropdown:SetPoint("TOPLEFT", outlineDesc, "BOTTOMLEFT", 0, -8)
	outlineDropdown:SetOptions(OUTLINE_OPTIONS)
	local function RefreshOutlineDropdownText()
		outlineDropdown:SetValue(XalsQuestCompassDB.outlineKey)
	end
	RefreshOutlineDropdownText()
	outlineDropdown.OnSelect = function(key)
		XalsQuestCompassDB.outlineKey = key
		RefreshOutlineDropdownText()
		ApplyFontSettings()
	end

	-- Card 3: Font Size (slider)
	local sizeDesc = AddCardHeader(fontScrollChild, outlineDropdown, CARD_GAP, "Font Size", "Adjust the size of the text used throughout the quest window.")
	local sizeSlider = Brand.MakeSlider("XalsQuestCompassFontSizeSlider", fontScrollChild, 220)
	sizeSlider:SetPoint("TOPLEFT", sizeDesc, "BOTTOMLEFT", 0, -14)
	sizeSlider:SetMinMaxValues(10, 22)
	sizeSlider:SetValueStep(1)
	sizeSlider:SetObeyStepOnDrag(true)	-- Own FontString, not the template's built-in "Text" region - that region
	-- never actually rendered here across two attempts at repositioning it,
	-- and OptionsSliderTemplate's internals have a documented history of
	-- shifting/being altered across WoW versions. This one is guaranteed to
	-- show regardless of what the template does internally.
	local sizeValueText = fontScrollChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sizeValueText:SetPoint("LEFT", sizeSlider, "RIGHT", 14, 0)
	BumpFont(sizeValueText, PANEL_LABEL_FONT_SIZE)
	sizeValueText:SetTextColor(Brand.HEADER_COLOR[1], Brand.HEADER_COLOR[2], Brand.HEADER_COLOR[3])
	local function UpdateSizeSliderText()
		sizeValueText:SetText("Font Size: " .. (XalsQuestCompassDB.fontSize or 13))
	end
	sizeSlider:SetValue(XalsQuestCompassDB.fontSize or 13)
	UpdateSizeSliderText()
	sizeSlider:SetScript("OnValueChanged", function(self, value)
		value = math.floor(value + 0.5)
		XalsQuestCompassDB.fontSize = value
		ApplyFontSettings()
		UpdateSizeSliderText()
	end)

	-- Card 4: Text Shadow (checkbox + color swatch)
	local shadowCB, shadowAnchor = AddSettingCard(fontScrollChild, sizeSlider, CARD_GAP,
		"Text Shadow", "Adds a subtle drop shadow behind the text for better contrast. Click the swatch to pick a custom shadow color.",
		XalsQuestCompassDB.fontShadow,
		function(self)
			XalsQuestCompassDB.fontShadow = self:GetChecked() and true or false
			ApplyFontSettings()
		end)
	local shadowSwatch = AddColorSwatch(fontScrollChild, shadowCB, XalsQuestCompassDB.shadowColor, ApplyFontSettings)

	-- Card 5: Font Color - a custom color swatch, plus a separate "use
	-- class color instead" checkbox as an override. Anchored off the swatch
	-- (not the checkbox) since the swatch now sits below the checkbox and
	-- is the true bottom of card 4.
	local fontColorDesc = AddCardHeader(fontScrollChild, shadowSwatch, CARD_GAP, "Font Color",
		"Pick a custom color for quest titles, or use your own class color instead.", -4)

	local classColorCB = Brand.MakeCheckbox(fontScrollChild, 22)
	classColorCB:SetPoint("TOPLEFT", fontColorDesc, "BOTTOMLEFT", -2, -12)
	local classColorLabel = fontScrollChild:CreateFontString(nil, "OVERLAY")
	classColorLabel:SetFont(Brand.BODY_FONT_PATH, PANEL_LABEL_FONT_SIZE, "")
	classColorLabel:SetTextColor(Brand.TEXT_COLOR[1], Brand.TEXT_COLOR[2], Brand.TEXT_COLOR[3])
	classColorLabel:SetPoint("LEFT", classColorCB, "RIGHT", 6, 0)
	classColorLabel:SetText("Use my class color instead")
	classColorCB:SetChecked(XalsQuestCompassDB.useClassColor)
	classColorCB.OnToggle = function(self)
		XalsQuestCompassDB.useClassColor = self:GetChecked() and true or false
		RefreshList()
	end
	local fontColorSwatch = AddColorSwatch(fontScrollChild, classColorCB, XalsQuestCompassDB.customFontColor, RefreshList)

	-- Deferred one frame so GetTop()/GetBottom() reflect real, rendered
	-- positions rather than being measured before layout has actually run -
	-- this is what makes the scrollbar's overflow detection genuinely
	-- accurate instead of a guessed content height.
	fontPanel:SetScript("OnShow", function()
		shadowCB:SetChecked(XalsQuestCompassDB.fontShadow)
		classColorCB:SetChecked(XalsQuestCompassDB.useClassColor)
		sizeSlider:SetValue(XalsQuestCompassDB.fontSize or 13)
		RefreshFontDropdownText()
		RefreshOutlineDropdownText()
		C_Timer.After(0, function()
			LayoutCards(fontScrollChild, fontColorSwatch)
			UpdateFontScroll()
		end)
	end)

	----------------------------------------------------------------
	-- Display panel - UI Scaling (the "Window Scale" slider, migrated here
	-- from the old flat native-settings panel) plus ElvUI Skinning (an
	-- opt-in runtime toggle - see BrandStyle.lua's Brand.GetElvUISkins).
	-- More cards TBD as they're named.
	----------------------------------------------------------------
	local displayPanel = CreateFrame("Frame", nil, contentArea)
	displayPanel:SetAllPoints(contentArea)
	displayPanel:Hide()

	local displayChild, UpdateDisplayScroll = CreateScrollableSection(displayPanel)

	local scaleDesc = AddCardHeader(displayChild, nil, -16, "UI Scaling", "Adjust the size of the whole quest window.")
	local scaleSlider = Brand.MakeSlider("XalsQuestCompassDisplayScaleSlider", displayChild, 220)
	scaleSlider:SetPoint("TOPLEFT", scaleDesc, "BOTTOMLEFT", 0, -14)
	scaleSlider:SetMinMaxValues(0.7, 1.5)
	scaleSlider:SetValueStep(0.05)
	scaleSlider:SetObeyStepOnDrag(true)	-- Own FontString, not the template's built-in "Text" region - see the
	-- matching comment on the Font Size slider for why.
	local scaleValueText = displayChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	scaleValueText:SetPoint("LEFT", scaleSlider, "RIGHT", 14, 0)
	BumpFont(scaleValueText, PANEL_LABEL_FONT_SIZE)
	scaleValueText:SetTextColor(Brand.HEADER_COLOR[1], Brand.HEADER_COLOR[2], Brand.HEADER_COLOR[3])
	local function UpdateDisplayScaleText()
		scaleValueText:SetText(string.format("Window Scale: %.2f", XalsQuestCompassDB.windowScale or 1.0))
	end
	scaleSlider:SetValue(XalsQuestCompassDB.windowScale or 1.0)
	UpdateDisplayScaleText()
	scaleSlider:SetScript("OnValueChanged", function(self, value)
		value = math.floor(value * 20 + 0.5) / 20
		XalsQuestCompassDB.windowScale = value
		ApplyFontSettings()
		UpdateDisplayScaleText()
	end)

	-- X/Y position fields for the floating icon - a small number
	-- field with its own up/down nudge arrows, not a slider. A slider (or
	-- plain dragging) can overshoot the exact spot wanted; a single arrow
	-- click always moves by exactly one step, confirmed as the preferred
	-- control for pixel-precise placement.
	local ICON_NUDGE_STEP = 1
	local posDesc = AddCardHeader(displayChild, scaleSlider, CARD_GAP, "Icon Position and Size",
		"Icon Position (drag the icon on screen, or nudge it here)")

	local function LabelCoordField(box, anchorTo, axisLabel)
		box:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", 0, -18)
		local axisText = displayChild:CreateFontString(nil, "OVERLAY")
		axisText:SetFont(Brand.BODY_FONT_PATH, 11, "")
		axisText:SetTextColor(Brand.DESC_COLOR[1], Brand.DESC_COLOR[2], Brand.DESC_COLOR[3], 1)
		axisText:SetPoint("BOTTOMLEFT", box, "TOPLEFT", 2, 2)
		axisText:SetText(axisLabel)
	end

	local function MakeCoordField(anchorTo, axisLabel)
		-- Stone/scroll: the number with an arrow on each side (right is more).
		local stepper = Brand.MakeStepper(displayChild)
		if stepper then
			LabelCoordField(stepper, anchorTo, axisLabel)
			return stepper
		end

		local box = CreateFrame("Frame", nil, displayChild, "BackdropTemplate")
		box:SetSize(70, 26)
		box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
		box:SetBackdropColor(Brand.INPUT_BG[1], Brand.INPUT_BG[2], Brand.INPUT_BG[3], Brand.INPUT_BG[4])
		box:SetBackdropBorderColor(Brand.DIVIDER_COLOR[1], Brand.DIVIDER_COLOR[2], Brand.DIVIDER_COLOR[3], 1)
		LabelCoordField(box, anchorTo, axisLabel)

		local edit = CreateFrame("EditBox", nil, box)
		edit:SetPoint("LEFT", 6, 0)
		edit:SetPoint("RIGHT", -20, 0)
		edit:SetHeight(20)
		edit:SetAutoFocus(false)
		edit:SetNumeric(false)
		edit:SetMaxLetters(6)
		edit:SetFontObject(GameFontHighlightSmall)
		edit:SetTextColor(Brand.BODY_COLOR[1], Brand.BODY_COLOR[2], Brand.BODY_COLOR[3], 1)
		edit:SetJustifyH("LEFT")
		edit:SetScript("OnEscapePressed", edit.ClearFocus)

		-- Blizzard's own scrollbar arrow textures (UIPanelScrollFrameTemplate's
		-- ScrollUpButton/ScrollDownButton use these same four states) - real,
		-- confirmed assets rather than a guessed texture path.
		local nudgeUp = CreateFrame("Button", nil, box)
		nudgeUp:SetSize(16, 12)
		nudgeUp:SetPoint("TOPRIGHT", 0, 0)
		nudgeUp:SetNormalTexture("Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Up")
		nudgeUp:SetPushedTexture("Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Down")
		nudgeUp:SetHighlightTexture("Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Highlight")

		local nudgeDown = CreateFrame("Button", nil, box)
		nudgeDown:SetSize(16, 12)
		nudgeDown:SetPoint("BOTTOMRIGHT", 0, 0)
		nudgeDown:SetNormalTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
		nudgeDown:SetPushedTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Down")
		nudgeDown:SetHighlightTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Highlight")

		box.edit = edit
		box.nudgeUp = nudgeUp
		box.nudgeDown = nudgeDown
		return box
	end

	local xField = MakeCoordField(posDesc, "X")
	local yField = MakeCoordField(posDesc, "Y")
	yField:ClearAllPoints()
	yField:SetPoint("TOPLEFT", xField, "TOPRIGHT", 16, 0)

	local function GetIconPos()
		return XalsQuestCompassDB.iconPos or defaults.iconPos
	end

	function XQC.SyncIconPositionFields()
		local pos = GetIconPos()
		xField.edit:SetText(tostring(math.floor(pos.x + 0.5)))
		yField.edit:SetText(tostring(math.floor(pos.y + 0.5)))
	end

	local function ApplyFieldPosition()
		local pos = GetIconPos()
		local x = tonumber(xField.edit:GetText()) or pos.x
		local y = tonumber(yField.edit:GetText()) or pos.y
		XQC.SetIconPosition(x, y)
	end

	xField.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); ApplyFieldPosition() end)
	xField.edit:SetScript("OnEditFocusLost", ApplyFieldPosition)
	yField.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); ApplyFieldPosition() end)
	yField.edit:SetScript("OnEditFocusLost", ApplyFieldPosition)

	xField.nudgeUp:SetScript("OnClick", function()
		local pos = GetIconPos()
		XQC.SetIconPosition(pos.x + ICON_NUDGE_STEP, pos.y)
	end)
	xField.nudgeDown:SetScript("OnClick", function()
		local pos = GetIconPos()
		XQC.SetIconPosition(pos.x - ICON_NUDGE_STEP, pos.y)
	end)
	yField.nudgeUp:SetScript("OnClick", function()
		local pos = GetIconPos()
		XQC.SetIconPosition(pos.x, pos.y + ICON_NUDGE_STEP)
	end)
	yField.nudgeDown:SetScript("OnClick", function()
		local pos = GetIconPos()
		XQC.SetIconPosition(pos.x, pos.y - ICON_NUDGE_STEP)
	end)

	-- Icon size - same slider template/pattern as the Window Scale and Font
	-- Size sliders elsewhere in this panel, not a new control type.
	local iconSizeSlider = Brand.MakeSlider("XalsQuestCompassIconSizeSlider", displayChild, 220)
	iconSizeSlider:SetPoint("TOPLEFT", xField, "BOTTOMLEFT", 0, -18)
	iconSizeSlider:SetMinMaxValues(24, 96)
	iconSizeSlider:SetValueStep(2)
	iconSizeSlider:SetObeyStepOnDrag(true)
	local iconSizeValueText = displayChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	iconSizeValueText:SetPoint("LEFT", iconSizeSlider, "RIGHT", 14, 0)
	BumpFont(iconSizeValueText, PANEL_LABEL_FONT_SIZE)
	iconSizeValueText:SetTextColor(Brand.HEADER_COLOR[1], Brand.HEADER_COLOR[2], Brand.HEADER_COLOR[3])
	local function UpdateIconSizeText()
		iconSizeValueText:SetText("Icon Size: " .. (XalsQuestCompassDB.iconSize or defaults.iconSize))
	end
	iconSizeSlider:SetValue(XalsQuestCompassDB.iconSize or defaults.iconSize)
	UpdateIconSizeText()
	iconSizeSlider:SetScript("OnValueChanged", function(self, value)
		value = math.floor(value + 0.5)
		XQC.SetIconSize(value)
		UpdateIconSizeText()
	end)

	XQC.SyncIconPositionFields()

	local elvDesc = AddCardHeader(displayChild, iconSizeSlider, CARD_GAP, "ElvUI Skinning (Experimental)",
		"If you use ElvUI, the main quest window can defer to ElvUI's own look instead of Xal's default style. Requires ElvUI to be installed. Changes apply after /reload. This is new and not widely tested yet - if something looks off with it on, let Xal know.")
	local elvCB = Brand.MakeCheckbox(displayChild, 22)
	elvCB:SetPoint("TOPLEFT", elvDesc, "BOTTOMLEFT", -2, -12)
	local elvLabel = displayChild:CreateFontString(nil, "OVERLAY")
	elvLabel:SetFont(Brand.BODY_FONT_PATH, PANEL_LABEL_FONT_SIZE, "")
	elvLabel:SetTextColor(Brand.TEXT_COLOR[1], Brand.TEXT_COLOR[2], Brand.TEXT_COLOR[3])
	elvLabel:SetPoint("LEFT", elvCB, "RIGHT", 6, 0)
	elvLabel:SetText("Enable ElvUI Skinning (Experimental)")
	elvCB:SetChecked(XalsQuestCompassDB.elvuiSkinning)
	elvCB.OnToggle = function(self)
		XalsQuestCompassDB.elvuiSkinning = self:GetChecked() and true or false
		print("|cff33ff99Xal's Quest Compass:|r ElvUI Skinning " .. (XalsQuestCompassDB.elvuiSkinning and "enabled" or "disabled") .. " - /reload to apply.")
	end

	local ELV_DESC_BASE = "If you use ElvUI, the main quest window can defer to ElvUI's own look instead of Xal's default style. Requires ElvUI to be installed. Changes apply after /reload. This is new and not widely tested yet - if something looks off with it on, let Xal know."
	-- Grayed out and unclickable when ElvUI isn't actually installed - a
	-- normal-looking, clickable toggle that silently does nothing reads as
	-- broken rather than inert (caught 2026-08-13).
	local function UpdateElvCBAvailability()
		if Brand.IsElvUIAvailable() then
			elvCB:EnableMouse(true)
			elvCB:SetAlpha(1)
			elvLabel:SetAlpha(1)
			elvDesc:SetText(ELV_DESC_BASE)
		else
			elvCB:EnableMouse(false)
			elvCB:SetAlpha(0.4)
			elvLabel:SetAlpha(0.4)
			elvDesc:SetText(ELV_DESC_BASE .. " |cffff4444ElvUI not detected.|r")
		end
	end
	UpdateElvCBAvailability()

	displayPanel:SetScript("OnShow", function()
		scaleSlider:SetValue(XalsQuestCompassDB.windowScale or 1.0)
		UpdateDisplayScaleText()
		XQC.SyncIconPositionFields()
		iconSizeSlider:SetValue(XalsQuestCompassDB.iconSize or defaults.iconSize)
		UpdateIconSizeText()
		elvCB:SetChecked(XalsQuestCompassDB.elvuiSkinning)
		UpdateElvCBAvailability()
		C_Timer.After(0, function()
			LayoutCards(displayChild, elvCB)
			UpdateDisplayScroll()
		end)
	end)

	----------------------------------------------------------------
	-- Sidebar tabs - every section has real content now.
	----------------------------------------------------------------
	----------------------------------------------------------------
	-- Skin panel - the style (shapes, XalsStyles.lua) and the skin (colors,
	-- XalsSkins.lua), both shared by every Xal's addon. Picking either redraws
	-- every window right away (XQC.ApplyStyleLive / XQC.ApplySkinLive).
	----------------------------------------------------------------
	local skinPanel = CreateFrame("Frame", nil, contentArea)
	skinPanel:SetAllPoints(contentArea)
	skinPanel:Hide()

	local skinChild, UpdateSkinScroll = CreateScrollableSection(skinPanel)
	local styleDesc = AddCardHeader(skinChild, nil, -16, "Style", "The shape of every Quest Compass window.")
	local stylePicker = Brand.MakeStylePicker(skinChild, function(key)
		-- This window is about to be rebuilt, so wait until the click has finished.
		C_Timer.After(0, function() XQC.ApplyStyleLive(key) end)
	end)
	stylePicker:SetPoint("TOPLEFT", styleDesc, "BOTTOMLEFT", 0, Brand.IsStyled() and -20 or -16)
	local skinDesc = AddCardHeader(skinChild, stylePicker, CARD_GAP, "Skin",
		"The colors every Quest Compass window uses. The layout never changes.")
	local lastSkinTile = skinDesc
	local Skins = Brand.GetSkins()
	if Skins then
		local function HexRgb(hex)
			local h = hex:gsub("#", "")
			return tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255
		end
		local TILE_W, TILE_H, TILE_GAP = 144, 112, 10
		local firstTile
		-- Stone/scroll tiles are little framed windows and need a bit more room.
		local rowStep = Brand.IsStyled() and 126 or TILE_H + TILE_GAP
		for i, key in ipairs(Skins.ORDER) do
			local p = Skins.Get(key)
			local picked = (key == Brand.skinKey)
			local tile = Brand.MakeSkinTile(skinChild, p, Skins.LABELS[key], picked)
			if not tile then
				tile = CreateFrame("Button", nil, skinChild)
				tile:SetSize(TILE_W, TILE_H)
				local fill = tile:CreateTexture(nil, "BACKGROUND")
				fill:SetAllPoints()
				fill:SetColorTexture(CardColor())
				local rim = Brand.Rim(tile, picked and "tileOn" or "tile", tile, 3, 14)

				-- A little window in that skin's colors.
				local edge = tile:CreateTexture(nil, "BORDER")
				edge:SetPoint("TOPLEFT", 12, -12)
				edge:SetPoint("BOTTOMRIGHT", -12, 32)
				edge:SetColorTexture(HexRgb(p.line))
				local window = tile:CreateTexture(nil, "ARTWORK", nil, 1)
				window:SetPoint("TOPLEFT", edge, "TOPLEFT", 3, -3)
				window:SetPoint("BOTTOMRIGHT", edge, "BOTTOMRIGHT", -3, 3)
				window:SetColorTexture(HexRgb(p.window))
				local function Line(y, width, hex)
					local line = tile:CreateTexture(nil, "ARTWORK", nil, 2)
					line:SetPoint("TOPLEFT", window, "TOPLEFT", 9, -y)
					line:SetSize(width, 6)
					line:SetColorTexture(HexRgb(hex))
				end
				Line(9, 62, p.header)
				Line(23, 92, p.body)
				Line(37, 76, p.desc)

				local label = tile:CreateFontString(nil, "OVERLAY")
				label:SetFont(Brand.BODY_FONT_PATH_SEMIBOLD, 12, "")
				label:SetPoint("BOTTOM", tile, "BOTTOM", 0, 11)
				label:SetText(Skins.LABELS[key])
				local function PaintLabel()
					local c = picked and Brand.BODY_COLOR or Brand.DESC_COLOR
					label:SetTextColor(c[1], c[2], c[3], 1)
				end
				PaintLabel()
				tile:SetScript("OnEnter", function()
					rim:SetKind("tileOn")
					label:SetTextColor(Brand.HOVER_COLOR[1], Brand.HOVER_COLOR[2], Brand.HOVER_COLOR[3], 1)
				end)
				tile:SetScript("OnLeave", function()
					rim:SetKind(picked and "tileOn" or "tile")
					PaintLabel()
				end)
			end
			tile:SetScript("OnClick", function()
				if key == Brand.skinKey then return end
				-- This window is about to be rebuilt, so wait until the click has finished.
				C_Timer.After(0, function() XQC.ApplySkinLive(key) end)
			end)

			if not firstTile then
				tile:SetPoint("TOPLEFT", skinDesc, "BOTTOMLEFT", 0, Brand.IsStyled() and -20 or -16)
				firstTile = tile
			else
				local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
				tile:SetPoint("TOPLEFT", firstTile, "TOPLEFT", col * (TILE_W + TILE_GAP), -row * rowStep)
			end
			lastSkinTile = tile
		end
	end
	skinPanel:SetScript("OnShow", function()
		C_Timer.After(0, function()
			LayoutCards(skinChild, lastSkinTile)
			UpdateSkinScroll()
		end)
	end)
	local SECTION_NAMES = { "Home", "Behavior", "Automation", "Font", "Display", "Skin" }
	local sectionPanels = { homePanel, behaviorPanel, automationPanel, fontPanel, displayPanel, skinPanel }
	local tabs = {}

	local function ShowSection(index)
		for i, tab in ipairs(tabs) do
			local picked = (i == index)
			tab:SetSelected(picked)
			-- Light text on the picked tab's pill, the skin's tab color otherwise.
			local c = picked and Brand.BODY_COLOR or Brand.TAB_COLOR
			tab:SetBorderColor(c[1], c[2], c[3])
		end
		for i, p in ipairs(sectionPanels) do
			if p then
				if i == index then p:Show() else p:Hide() end
			end
		end
	end

	local anchorTab = nil
	for i, name in ipairs(SECTION_NAMES) do
		local tab = Brand.MakeButton(sidebar, name, 124, 28, function() ShowSection(i) end)
		tab.label:SetFont(Brand.BODY_FONT_PATH_SEMIBOLD, 15, "")
		tab.label:ClearAllPoints()
		tab.label:SetPoint("LEFT", tab, "LEFT", Brand.StyleLayout().tabInset, 0)
		-- The pill shows only on the picked (or hovered) tab.
		if tab.SetPlain then tab:SetPlain(true) end
		if anchorTab then
			PixelUtil.SetPoint(tab, "TOPLEFT", anchorTab, "BOTTOMLEFT", 0, -8)
		else
			PixelUtil.SetPoint(tab, "TOPLEFT", sidebar, "TOPLEFT", 2, -14)
		end
		tabs[i] = tab
		anchorTab = tab
	end	ShowSection(pendingStartSection or 1)
	pendingStartSection = nil

	-- Standing Discord link - bottom of the sidebar (visible on every
	-- section, not just Home), not the header (the header row is title+Close
	-- only, per the standard above). Sized up from the base 92x20/21x16 -
	-- confirmed too small at its original size.
	if Brand.MakeDiscordLink then
		local discordLink = Brand.MakeDiscordLink(sidebar)
		discordLink:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMLEFT", 8, 4)
		discordLink:SetSize(116, 26)
		discordLink.icon:SetSize(27, 21)
		discordLink.label:SetFont(Brand.BODY_FONT_PATH_SEMIBOLD, 15, "")
	end

	----------------------------------------------------------------
	-- Footer: version + branding, fixed at the bottom of the whole window
	-- regardless of which section is showing.
	----------------------------------------------------------------
	local function GetInstalledVersion()
		local v
		if C_AddOns and C_AddOns.GetAddOnMetadata then
			v = C_AddOns.GetAddOnMetadata("XalsQuestCompass", "Version")
		elseif _G.GetAddOnMetadata then
			v = _G.GetAddOnMetadata("XalsQuestCompass", "Version")
		end
		if v == "@project-version@" then return "dev" end
		return v or "dev"
	end

	local installedVersion = GetInstalledVersion()
	local versionLabel = (installedVersion == "dev") and "dev build" or ("v" .. installedVersion)
	local footerText = Brand.FS(f, versionLabel .. "  \194\183  by Xal  \194\183  A Xal's Creation",
		Brand.BODY_FONT_PATH, 11, "", Brand.DESC_COLOR[1], Brand.DESC_COLOR[2], Brand.DESC_COLOR[3])
	-- Centered within the CONTENT area's span (divider to right border), not
	-- the whole window - centering across the full width read off-center
	-- once the sidebar was added, since the sidebar isn't part of this span.
	footerText:SetPoint("TOPLEFT", contentBg, "BOTTOMLEFT", 0, -11)
	footerText:SetPoint("TOPRIGHT", contentBg, "BOTTOMRIGHT", 0, -11)
	footerText:SetJustifyH("CENTER")

	f:Hide()
	standaloneFrame = f
	return f
end

-- A widget keeps the colors and style it was built with, so a change drops each
-- window and rebuilds it (whichever were open open again, the settings window
-- back on its Skin page); the Esc > Options page, built once, is updated in place.
local function RebuildWindows()
	local wasOpen = standaloneFrame and standaloneFrame:IsShown()
	if standaloneFrame then
		standaloneFrame:Hide()
		standaloneFrame = nil
	end
	pendingStartSection = 6 -- Skin is the sixth sidebar page
	local f = BuildStandaloneOptionsWindow()
	if wasOpen then f:Show() end

	if optionsPanel and optionsPanel.ApplySkin then optionsPanel.ApplySkin() end

	local windowWasOpen = QTT and QTT:IsShown()
	if QTT then
		QTT:Hide()
		CreateMainFrame()
		ApplyFontSettings()
	end
	local iconWasOpen = XQC.compactIcon and XQC.compactIcon:IsShown()
	if XQC.compactIcon then
		XQC.compactIcon:Hide()
		CreateCompactIcon()
	end
	if windowWasOpen then QTT:Show() end
	if iconWasOpen then XQC.UpdateCompactIcon(XQC.GetReadyQuests()) end
	XQC.Arrow.ApplySkin()
	RefreshList()
end

-- Switches skin (colors) without a reload.
function XQC.ApplySkinLive(key)
	XalsQuestCompassDB.skin = XQC.BrandStyle.ApplySkin(key)
	RebuildWindows()
end

-- Switches style (bubble, stone, scroll) without a reload.
function XQC.ApplyStyleLive(key)
	XalsQuestCompassDB.style = XQC.BrandStyle.ApplyStyle(key)
	RebuildWindows()
end

local function OpenOptionsPanel()
	local f = BuildStandaloneOptionsWindow()
	if f:IsShown() then
		f:Hide()
	else
		f:Show()
	end
end
XQC.OpenOptions = OpenOptionsPanel

-- Exposed for MinimapButton.lua's left-click (LibDataBroker has no direct
-- access to the QTT local, same reason OpenOptions is exposed above).
function XQC.ToggleWindow()
	if not QTT then return end
	if QTT:IsShown() then
		QTT:Hide()
	else
		QTT:Show()
	end
end

-------------------------------------------------
-- Main frame
-------------------------------------------------

function CreateMainFrame()
	local Brand = XQC.BrandStyle
	-- Width is fixed; RefreshList sets the height to fit what's showing.
	QTT = CreateFrame("Frame", "XalsQuestCompassFrame", UIParent, "BackdropTemplate")
	QTT:SetSize(WINDOW_WIDTH, 190)

	local p = XalsQuestCompassDB.point
	QTT:SetPoint(p[1], UIParent, p[2], p[3], p[4])

	QTT:SetMovable(true)
	QTT:EnableMouse(true)
	QTT:SetClampedToScreen(true)
	QTT:RegisterForDrag("LeftButton")
	-- Shift+drag to move, not a plain drag, so clicks and the mouse wheel on
	-- the card never fight with moving the window.
	QTT:SetScript("OnDragStart", function(self)
		if IsShiftKeyDown() then self:StartMoving() end
	end)
	QTT:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		SaveWindowPoint()
	end)
	QTT:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
		GameTooltip:SetText("Hold Shift and drag to move this window", nil, nil, nil, nil, true)
		GameTooltip:Show()
	end)
	QTT:SetScript("OnLeave", function() GameTooltip:Hide() end)

	-- The window's own fill and raised rim. With ElvUI Skinning on (and ElvUI
	-- installed), ElvUI's template is used instead.
	if Brand.GetElvUISkins() and QTT.SetTemplate then
		QTT:SetTemplate("Transparent")
	else
		Brand.ApplyBackground(QTT)
		Brand.DrawBorder(QTT)
	end

	QTT:SetFrameStrata("MEDIUM")
	QTT:SetToplevel(true)
	QTT:Hide()

	-- The shadow under card titles reads as a smudge on a light skin.
	rowNameFontObj:SetShadowColor(0, 0, 0, Brand.IS_LIGHT and 0 or 1)

	QTT.title = QTT:CreateFontString(nil, "OVERLAY")
	QTT.title:SetFont(Brand.TITLE_FONT_PATH, 19, "")
	if not Brand.IS_LIGHT then
		QTT.title:SetShadowOffset(2, -2)
		QTT.title:SetShadowColor(0, 0, 0, 1)
	end
	QTT.title:SetPoint("LEFT", QTT, "TOPLEFT", 18, -25)
	QTT.title:SetText("Quest Compass")
	QTT.title:SetTextColor(Brand.HEADER_COLOR[1], Brand.HEADER_COLOR[2], Brand.HEADER_COLOR[3])

	-- Clicking the title toggles minimized/expanded. A FontString can't take
	-- clicks, so a transparent button sits over it.
	QTT.titleClick = CreateFrame("Button", nil, QTT)
	QTT.titleClick:SetAllPoints(QTT.title)
	QTT.titleClick:SetScript("OnClick", function() XQC.ToggleMinimized() end)

	QTT.closeBtn = Brand.MakeButton(QTT, "Close", 58, 22, function() QTT:Hide() end)
	QTT.closeBtn:SetPoint("TOPRIGHT", QTT, "TOPRIGHT", -14, -14)

	QTT.countPill = Brand.MakeButton(QTT, "", 64, 22)
	QTT.countPill:SetPoint("RIGHT", QTT.closeBtn, "LEFT", -6, 0)
	QTT.countPill:EnableMouse(false)

	Brand.DrawHeaderDivider(QTT, 10, 40, WINDOW_WIDTH - 20)

	-- Everything below the header.
	local body = CreateFrame("Frame", nil, QTT)
	-- Stone/scroll move the card down, so its glow clears the header divider.
	body:SetPoint("TOPLEFT", QTT, "TOPLEFT", 16, -(BODY_TOP + Brand.StyleLayout().bodyDrop))
	body:SetPoint("BOTTOMRIGHT", QTT, "BOTTOMRIGHT", -16, 14)

	QTT.card = CreateCard(body)
	QTT.card:SetScript("OnMouseWheel", function(_, delta) StepQuest(delta) end)

	QTT.dots = {}
	for i = 1, MAX_DOTS do
		local dot = body:CreateTexture(nil, "OVERLAY")
		dot:SetTexture("Interface\\AddOns\\" .. ADDON_NAME .. "\\Textures\\3D\\PillKnob")
		dot:SetSize(10, 10)
		dot:Hide()
		QTT.dots[i] = dot
	end

	-- Totals for everything ready, under the dots.
	local worthText = body:CreateFontString(nil, "OVERLAY")
	worthText:SetFont(Brand.BODY_FONT_PATH_SEMIBOLD, 12, "")
	worthText:SetTextColor(Brand.BODY_COLOR[1], Brand.BODY_COLOR[2], Brand.BODY_COLOR[3])
	worthText:SetPoint("TOPLEFT", QTT.card, "BOTTOMLEFT", 0, -22)
	worthText:SetPoint("TOPRIGHT", QTT.card, "BOTTOMRIGHT", 0, -22)
	worthText:SetJustifyH("CENTER")
	worthText:SetSpacing(2)
	worthText:Hide()
	QTT.worthText = worthText

	-- Footer: Route All and the zone filter switch.
	local routeAllBtn = Brand.MakeButton(body, "Route All", 90, 28, function() StartRoute() end)
	routeAllBtn:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	QTT.routeAllBtn = routeAllBtn

	local zoneSwitch = Brand.MakeSwitch(body)
	zoneSwitch:SetPoint("RIGHT", body, "BOTTOMRIGHT", 0, 14)
	zoneSwitch:SetChecked(XalsQuestCompassDB.currentZoneOnly)
	zoneSwitch.OnToggle = function(self)
		XalsQuestCompassDB.currentZoneOnly = self:GetChecked() and true or false
		RefreshList()
	end
	QTT.zoneSwitch = zoneSwitch

	local zoneLabel = body:CreateFontString(nil, "OVERLAY")
	zoneLabel:SetFont(Brand.BODY_FONT_PATH, 12, "")
	zoneLabel:SetTextColor(Brand.BODY_COLOR[1], Brand.BODY_COLOR[2], Brand.BODY_COLOR[3])
	zoneLabel:SetPoint("RIGHT", zoneSwitch, "LEFT", -8, 0)
	zoneLabel:SetText("This zone only")
	QTT.zoneLabel = zoneLabel

	-- Active-route status (Stop X/Y + Skip/Cancel) takes over the footer while
	-- a route is running (UpdateRouteFooter).
	local routeStatusText = body:CreateFontString(nil, "OVERLAY")
	routeStatusText:SetFont(Brand.BODY_FONT_PATH_SEMIBOLD, 12, "")
	routeStatusText:SetTextColor(Brand.BODY_COLOR[1], Brand.BODY_COLOR[2], Brand.BODY_COLOR[3])
	routeStatusText:SetPoint("LEFT", body, "BOTTOMLEFT", 4, 14)
	routeStatusText:Hide()
	QTT.routeStatusText = routeStatusText

	local routeCancelBtn = Brand.MakeButton(body, "Cancel", 68, 28, function() StopRoute() end)
	routeCancelBtn:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
	routeCancelBtn:Hide()
	QTT.routeCancelBtn = routeCancelBtn

	local routeSkipBtn = Brand.MakeButton(body, "Skip", 56, 28, function() SkipStop() end)
	routeSkipBtn:SetPoint("RIGHT", routeCancelBtn, "LEFT", -6, 0)
	routeSkipBtn:Hide()
	QTT.routeSkipBtn = routeSkipBtn

	QTT.questArea = body

	QTT:SetScript("OnShow", function()
		-- An open window is never minimized, however it was opened.
		XalsQuestCompassDB.minimized = false
		if XQC.compactIcon then XQC.compactIcon:Hide() end
		RefreshList()
		if not QTT.ticker then
			QTT.ticker = C_Timer.NewTicker(1, RefreshList)
		end
	end)
	QTT:SetScript("OnHide", function(self)
		if self.ticker then
			self.ticker:Cancel()
			self.ticker = nil
		end
		RefreshList() -- puts the floating icon up in the window's place
	end)

	-- Deliberately NOT registered in UISpecialFrames -- Escape should not close
	-- this window (e.g. while adjusting your camera mid-navigation).
end

-------------------------------------------------
-- Compact icon (the default minimized-state display - see CompactStyle)
-------------------------------------------------

-- The floating alert: the gold owl, standing on its own. Dim and quiet with nothing
-- ready; lit, pulsing, with a ready count the instant something is. Hovering
-- lists what's ready, clicking opens the window. Separate from the minimap
-- button (MinimapButton.lua), which stays fixed to the minimap.
function CreateCompactIcon()
	local Brand = XQC.BrandStyle
	local textures = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Textures\\"
	local icon = CreateFrame("Button", "XalsQuestCompassCompactIcon", UIParent)
	icon:SetFrameStrata("MEDIUM")
	icon:SetMovable(true)
	-- A saved position past the screen edge would otherwise leave it invisible.
	icon:SetClampedToScreen(true)
	icon:EnableMouse(true)
	icon:RegisterForDrag("LeftButton")
	icon:Hide()
	XQC.compactIcon = icon

	local pos = XalsQuestCompassDB.iconPos or defaults.iconPos
	icon:SetPoint("CENTER", UIParent, "CENTER", pos.x, pos.y)

	-- Soft blue light behind the owl, pulsing while ready (gold when the ready
	-- quests would level the player up - see UpdateCompactIcon).
	local glow = icon:CreateTexture(nil, "BACKGROUND")
	glow:SetTexture(textures .. "Glow")
	glow:SetBlendMode("ADD")
	glow:SetPoint("CENTER")
	glow:SetVertexColor(0.25, 0.71, 0.91)
	glow:Hide()
	icon.glow = glow

	local glowAnim = glow:CreateAnimationGroup()
	glowAnim:SetLooping("BOUNCE")
	local glowAlpha = glowAnim:CreateAnimation("Alpha")
	glowAlpha:SetFromAlpha(0.3)
	glowAlpha:SetToAlpha(1)
	glowAlpha:SetDuration(0.8)
	glowAlpha:SetSmoothing("IN_OUT")
	icon.glowAnim = glowAnim

	local owl = icon:CreateTexture(nil, "ARTWORK")
	owl:SetTexture(textures .. "FloatOwl")
	owl:SetAllPoints()
	icon.owl = owl

	local badge = CreateFrame("Frame", nil, icon)
	badge:SetFrameLevel(icon:GetFrameLevel() + 2)
	-- A blue count disc with a gold rim.
	local badgeRim = badge:CreateTexture(nil, "BORDER")
	badgeRim:SetTexture(textures .. "3D\\PillKnob")
	badgeRim:SetAllPoints()
	badgeRim:SetVertexColor(0.95, 0.80, 0.42)
	local badgeDisc = badge:CreateTexture(nil, "ARTWORK")
	badgeDisc:SetTexture(textures .. "3D\\PillKnob")
	badgeDisc:SetPoint("TOPLEFT", 2, -2)
	badgeDisc:SetPoint("BOTTOMRIGHT", -2, 2)
	badgeDisc:SetVertexColor(0.16, 0.55, 0.78)
	local count = badge:CreateFontString(nil, "OVERLAY")
	count:SetPoint("CENTER")
	count:SetTextColor(1, 1, 1)
	count:SetShadowOffset(1, -1)
	count:SetShadowColor(0, 0, 0, 1)
	badge:Hide()
	icon.badge = badge
	icon.count = count

	-- Everything scales off the chosen icon size.
	function icon:Layout(size)
		self:SetSize(size, size)
		self.glow:SetSize(size * 1.75, size * 1.75)
		local badgeSize = math.max(14, size * 0.4)
		self.badge:SetSize(badgeSize, badgeSize)
		self.badge:ClearAllPoints()
		self.badge:SetPoint("CENTER", self, "BOTTOMRIGHT", -badgeSize * 0.3, badgeSize * 0.35)
		self.count:SetFont(Brand.BODY_FONT_PATH_SEMIBOLD, math.max(9, math.floor(badgeSize * 0.55)), "OUTLINE")
	end
	icon:Layout(XalsQuestCompassDB.iconSize or defaults.iconSize)

	icon:SetScript("OnDragStart", function(self) self:StartMoving() end)
	icon:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local cx, cy = self:GetCenter()
		local ux, uy = UIParent:GetCenter()
		local newPos = { x = cx - ux, y = cy - uy }
		XalsQuestCompassDB.iconPos = newPos
		if XQC.SyncIconPositionFields then XQC.SyncIconPositionFields() end
	end)

	icon:SetScript("OnClick", function()
		XalsQuestCompassDB.minimized = false
		icon:Hide()
		QTT:Show()
		RefreshList()
	end)

	icon:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Quest Compass", 1, 0.82, 0)
		local quests = self.cachedQuests or {}
		if #quests == 0 then
			GameTooltip:AddLine("Nothing ready to turn in.", 0.6, 0.6, 0.6)
		else
			GameTooltip:AddDoubleLine("Ready to turn in", tostring(#quests), 1, 1, 1, ZONE_BLUE[1], ZONE_BLUE[2], ZONE_BLUE[3])
			for i, q in ipairs(quests) do
				if i > 5 then
					GameTooltip:AddLine(string.format("...and %d more", #quests - 5), 0.6, 0.6, 0.6)
					break
				end
				GameTooltip:AddDoubleLine(q.title or "Quest", FormatDistance(q), 1, 1, 1, 0.6, 0.6, 0.6)
			end
			local worth = XQC.ReadyWorthText(quests)
			if worth then
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine(worth, 1, 0.82, 0, true)
			end
			GameTooltip:AddLine(" ")
		end
		GameTooltip:AddLine("Click to open", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	icon:SetScript("OnLeave", function() GameTooltip:Hide() end)

	-- The window has its own 1-second ticker, but it only runs while the window
	-- is shown. Some zone changes (entering Housing, for one) fire none of the
	-- events this addon listens for, so the icon keeps its own.
	icon:SetScript("OnShow", function()
		if not icon.ticker then
			icon.ticker = C_Timer.NewTicker(1, RefreshList)
		end
	end)
	icon:SetScript("OnHide", function()
		icon.glowAnim:Stop()
		if icon.ticker then
			icon.ticker:Cancel()
			icon.ticker = nil
		end
	end)

	return icon
end

-- Applies the saved icon position to the icon frame and (if the settings
-- panel's X/Y fields are currently built) syncs their displayed values -
-- shared by the drag handler and the nudge-arrow settings controls.
function XQC.SetIconPosition(x, y)
	XalsQuestCompassDB.iconPos = { x = x, y = y }
	if XQC.compactIcon then
		XQC.compactIcon:ClearAllPoints()
		XQC.compactIcon:SetPoint("CENTER", UIParent, "CENTER", x, y)
	end
	if XQC.SyncIconPositionFields then XQC.SyncIconPositionFields() end
end

function XQC.SetIconSize(size)
	XalsQuestCompassDB.iconSize = size
	if XQC.compactIcon then XQC.compactIcon:Layout(size) end
end

-- Lights or dims the icon for the current ready list, and keeps the list for
-- the tooltip. Called from RefreshList.
function XQC.UpdateCompactIcon(quests)
	local icon = XQC.compactIcon
	if not icon then return end
	icon.cachedQuests = quests
	local ready = #quests > 0
	icon:Show()
	icon:SetAlpha(ready and 1 or 0.7)
	icon.owl:SetDesaturated(not ready)
	icon.badge:SetShown(ready)
	icon.glow:SetShown(ready)
	if ready then
		icon.count:SetText(#quests)
		if not icon.glowAnim:IsPlaying() then icon.glowAnim:Play() end
		-- Gold glow when handing everything in would level the player up.
		if XQC.ReadyLevelsUp(quests) then
			icon.glow:SetVertexColor(1, 0.82, 0.2)
		else
			icon.glow:SetVertexColor(0.25, 0.71, 0.91)
		end
	else
		icon.glowAnim:Stop()
	end
end

-- Minimap button now lives in MinimapButton.lua (LibDataBroker + LibDBIcon,
-- same pattern as Routes/Courier) - see that file. XQC.ToggleWindow/
-- XQC.OpenOptions above are what it calls back into.

-------------------------------------------------
-- Automation (auto turn-in / auto accept)
-------------------------------------------------
-- Both OFF by default -- opt-in only, never decided for the player.
--
-- Auto turn-in only completes a quest when there's nothing to actually decide:
-- zero or one possible reward means there's no real choice, so it's handed in
-- automatically. Two or more reward choices means a real decision, so it's left
-- alone and the normal reward window opens for the player to pick themselves.
-- Quests that cost money to turn in are also left alone, so this never spends
-- the player's gold without asking.
--
-- Auto accept skips a few quest types known to behave oddly under automation
-- (escort/item-start/area-trigger/adventure-map/PvP-flagged quests) and leaves
-- those for the player to accept normally, rather than risk mishandling them.
--
-- Holding Shift pauses both, at any time, so the player can always step in.

local function AutomationPaused()
	return IsShiftKeyDown()
end

-- Turn-in side: NPCs with a Gossip frame (most modern quest-givers)
local function HandleGossipShow()
	if AutomationPaused() then return end

	if XalsQuestCompassDB.autoTurnIn and C_GossipInfo.GetActiveQuests then
		for _, questInfo in ipairs(C_GossipInfo.GetActiveQuests()) do
			if questInfo.isComplete then
				pcall(C_GossipInfo.SelectActiveQuest, questInfo.questID)
				return
			end
		end
	end

	if XalsQuestCompassDB.autoAccept and C_GossipInfo.GetAvailableQuests then
		for _, questInfo in ipairs(C_GossipInfo.GetAvailableQuests()) do
			pcall(C_GossipInfo.SelectAvailableQuest, questInfo.questID)
			return
		end
	end
end

-- Turn-in side: NPCs with a plain quest list and no Gossip frame (index-based, not questID-based)
local function HandleQuestGreeting()
	if AutomationPaused() then return end

	if XalsQuestCompassDB.autoTurnIn then
		for index = 1, GetNumActiveQuests() do
			local _, isComplete = GetActiveTitle(index)
			if isComplete then
				pcall(SelectActiveQuest, index)
				return
			end
		end
	end

	if XalsQuestCompassDB.autoAccept then
		if GetNumAvailableQuests() > 0 then
			pcall(SelectAvailableQuest, 1)
			return
		end
	end
end

-- Accept side: the quest-detail panel just opened for an offered quest
local function HandleQuestDetail(questStartItemID)
	if not XalsQuestCompassDB.autoAccept then return end
	if AutomationPaused() then return end

	-- Already auto-accepted by the game (e.g. certain scripted/story beats) --
	-- this is just a notification popup, not a real accept decision.
	if QuestGetAutoAccept and QuestGetAutoAccept() then
		AcknowledgeAutoAcceptQuest()
		local questID = GetQuestID and GetQuestID()
		if questID and questID > 0 and RemoveAutoQuestPopUp then
			RemoveAutoQuestPopUp(questID)
		end
		return
	end

	-- Skip quest types known to behave oddly under automation -- leave these
	-- for the player to accept normally rather than risk mishandling them.
	if questStartItemID and questStartItemID > 0 then return end
	if QuestIsFromAreaTrigger and QuestIsFromAreaTrigger() then return end
	if QuestIsFromAdventureMap and QuestIsFromAdventureMap() then return end
	if QuestFlagsPVP and QuestFlagsPVP() then return end

	pcall(AcceptQuest)
end

-- Accept side: party-shared / escort-style quests ask for a separate confirm
local function HandleQuestAcceptConfirm()
	if not XalsQuestCompassDB.autoAccept then return end
	if AutomationPaused() then return end
	pcall(ConfirmAcceptQuest)
end

-- Turn-in side: the progress panel just opened -- advance to the reward panel
-- if every objective is actually done (a quest can be "in progress" here
-- without being complete yet).
local function HandleQuestProgress()
	if not XalsQuestCompassDB.autoTurnIn then return end
	if AutomationPaused() then return end
	if IsQuestCompletable and IsQuestCompletable() then
		pcall(CompleteQuest)
	end
end

-- Turn-in side: the reward panel just opened -- complete it only when there's
-- nothing to actually choose, and never when it costs the player money.
local function HandleQuestComplete()
	if not XalsQuestCompassDB.autoTurnIn then return end
	if AutomationPaused() then return end

	local numChoices = GetNumQuestChoices()
	if numChoices > 1 then return end -- a real choice -- leave it for the player

	local money = GetQuestMoneyToGet()
	if money and money > 0 then return end -- never auto-spend the player's gold

	pcall(GetQuestReward, numChoices == 1 and 1 or 0)
end

-------------------------------------------------
-- Events
-------------------------------------------------

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("QUEST_LOG_UPDATE")
eventFrame:RegisterEvent("QUEST_WATCH_LIST_CHANGED")
eventFrame:RegisterEvent("UNIT_QUEST_LOG_CHANGED")
-- SUPER_TRACKING_CHANGED belongs to the retail-only C_SuperTrack system and
-- doesn't exist on Classic at all - registering it there throws "Attempt to
-- register unknown event" immediately, which stops this ENTIRE file from
-- ever finishing (nothing after this point would ever run, including the
-- ADDON_LOADED handler - this was a total, silent addon failure on Classic
-- until fixed). Classic has its own equivalently-named event instead.
-- Forever can't be told apart from retail by the check above, so each name is tried under pcall (an unknown event throws).
local superTrackEvents = IS_CLASSIC and { "SUPER_TRACKED_QUEST_CHANGED", "SUPER_TRACKING_CHANGED" }
	or { "SUPER_TRACKING_CHANGED", "SUPER_TRACKED_QUEST_CHANGED" }
for _, eventName in ipairs(superTrackEvents) do
	if pcall(eventFrame.RegisterEvent, eventFrame, eventName) then break end
end
eventFrame:RegisterEvent("ZONE_CHANGED")
eventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
eventFrame:RegisterEvent("ZONE_CHANGED_INDOORS")
eventFrame:RegisterEvent("GOSSIP_SHOW")
eventFrame:RegisterEvent("QUEST_GREETING")
eventFrame:RegisterEvent("QUEST_DETAIL")
eventFrame:RegisterEvent("QUEST_ACCEPT_CONFIRM")
eventFrame:RegisterEvent("QUEST_PROGRESS")
eventFrame:RegisterEvent("QUEST_COMPLETE")
-- Route All advance signals - QUEST_TURNED_IN is the authoritative "a quest
-- in the route just got turned in" event (identical on all three flavors -
-- see the Route planning section above), QUEST_REMOVED covers a quest
-- leaving the route some other way (abandoned, expired, reset).
eventFrame:RegisterEvent("QUEST_TURNED_IN")
eventFrame:RegisterEvent("QUEST_REMOVED")

eventFrame:SetScript("OnEvent", function(self, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == ADDON_NAME then
			-- Each step runs even if an earlier one fails, so one broken
			-- piece can never silently stop the rest (or the login message)
			-- from happening.
			local function RegisterMinimapButton()
				if XQC.MinimapButton and XQC.MinimapButton.Register then
					XQC.MinimapButton:Register()
				end
			end
			local function ShowWhatsNew()
				if XQC.WhatsNew and XQC.WhatsNew.CheckAndShow then
					XQC.WhatsNew:CheckAndShow()
				end
			end
			local steps = { InitDB, ApplyFontSettings, CreateMainFrame, CreateCompactIcon, RegisterMinimapButton, CreateOptionsPanel, ShowWhatsNew }
			for _, step in ipairs(steps) do
				local ok, err = pcall(step)
				if not ok then
					print("|cffff4444Xal's Quest Compass:|r a startup step failed - |cffffff00" .. tostring(err) .. "|r")
				end
			end
			print("|cff33ff99Xal's Quest Compass|r loaded. Type |cffffff00/xqc|r to toggle the window, or click the minimap button.")
			self:UnregisterEvent("ADDON_LOADED")
		end
	elseif event == "GOSSIP_SHOW" then
		HandleGossipShow()
		MergeGossipQuestsIntoCurrentStop()
	elseif event == "QUEST_GREETING" then
		HandleQuestGreeting()
	elseif event == "QUEST_DETAIL" then
		HandleQuestDetail(arg1)
	elseif event == "QUEST_ACCEPT_CONFIRM" then
		HandleQuestAcceptConfirm()
	elseif event == "QUEST_PROGRESS" then
		HandleQuestProgress()
	elseif event == "QUEST_COMPLETE" then
		HandleQuestComplete()
	elseif event == "QUEST_TURNED_IN" then
		HandleQuestTurnedIn(arg1)
		if IS_FOREVER and arg1 and XalsQuestCompassDB.questSpots then XalsQuestCompassDB.questSpots[arg1] = nil end
		RefreshList()
	elseif event == "QUEST_REMOVED" then
		RemoveQuestFromRoute(arg1)
		if IS_FOREVER and arg1 and XalsQuestCompassDB.questSpots then XalsQuestCompassDB.questSpots[arg1] = nil end
		RefreshList()
	elseif event == "QUEST_LOG_UPDATE" then
		ValidateRouteAgainstLog()
		RefreshList()
	else
		RefreshList()
	end
end)

-------------------------------------------------
-- Slash commands
-------------------------------------------------

SLASH_XALSQC1 = "/xqc"
SLASH_XALSQC2 = "/questcompass"
SLASH_XALSQC3 = "/qtt" -- legacy alias from the old name, kept so old habits still work
SLASH_XALSQC4 = "/questturnin" -- legacy alias
SlashCmdList["XALSQC"] = function(msg)
	msg = (msg or ""):lower():match("^%s*(.-)%s*$")

	if not QTT then
		print("|cffff4444Xal's Quest Compass:|r the window didn't initialize. Try /reload, and if that doesn't help, check for Lua errors (type /console scriptErrors 1 then reload).")
		return
	end

	if msg == "show" then
		QTT:Show()
	elseif msg == "hide" then
		QTT:Hide()
	elseif msg == "options" or msg == "config" or msg == "settings" then
		OpenOptionsPanel()
	elseif msg == "nav" or msg == "navigate" or msg == "go" then
		local quests = GetTurnInQuests()
		if quests[1] then
			NavigateToQuest(quests[1].questID, quests[1].title)
		else
			print("|cff33ff99Xal's Quest Compass:|r No quests are ready to turn in.")
		end
	else
		if QTT:IsShown() then
			QTT:Hide()
		else
			QTT:Show()
		end
	end
end
