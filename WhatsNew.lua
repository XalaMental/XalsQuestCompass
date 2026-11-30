-- WhatsNew.lua
-- Xal's Quest Compass
--
-- Shows a "what's new" splash automatically the FIRST time a player logs in
-- after the addon has been updated to a new version - never during normal,
-- unchanged play. Compares the addon's real installed version (read from the
-- .toc at runtime) against the last version this player actually saw, and
-- only pops up when they differ.
--
-- Update WHATS_NEW below every release to match CHANGELOG.md - one more file
-- touched during normal release prep. The version NUMBER shown does NOT need
-- updating here - it's read live from the real installed .toc version.
XQC = XQC or {}
XQC.WhatsNew = {}
local W = XQC.WhatsNew
local Brand = XQC.BrandStyle

-- ── Update this block every release to match CHANGELOG.md ──────
W.WHATS_NEW = {
	date = "November 30, 2026",
	intro = "A rebuilt quest window, two new styles, and an owl that points you to your turn-in.",
	sections = {
		{ heading = "New", items = {
			"A rebuilt quest window: one ready quest per card. Scroll the mouse wheel to see the rest.",
			"Stone and Scroll styles beside Bubble, picked on the Skin page in settings.",
			"A compass arrow, with your walk drawn on the maps. Needs Shortest Path Forever.",
			"A redrawn floating icon that glows with a count when quests are ready.",
		} },
		{ heading = "Changed", items = {
			"The minimized bar and the actions menu (Navigate to Nearest, Track All, Untrack All) are gone.",
		} },
		{ heading = "Fixed", items = {
			"Route All finds your ready quests again.",
			"\"This zone only\" no longer hides ready quests, and Forever now remembers turn-in spots.",
		} },
	},
}

-- ── Version check ────────────────────────────────────────────
local function GetInstalledVersion()
	local v
	if C_AddOns and C_AddOns.GetAddOnMetadata then
		v = C_AddOns.GetAddOnMetadata("XalsQuestCompass", "Version")
	elseif _G.GetAddOnMetadata then
		v = _G.GetAddOnMetadata("XalsQuestCompass", "Version")
	end
	if v == "@project-version@" then
		return "dev"
	end
	return v
end

local FW = 460
local MAX_FH = 560

local function BuildFrame(installedVersion)
	local f = CreateFrame("Frame", "XalsQuestCompassWhatsNewFrame", UIParent)
	f:SetSize(FW, 360)
	-- Default offset from dead-center, same reasoning as the standalone
	-- options window - only used the first time; once dragged, its real
	-- position is remembered permanently (XalsQuestCompassDB.whatsNewPoint).
	local savedPoint = XalsQuestCompassDB.whatsNewPoint
	if savedPoint then
		f:SetPoint(savedPoint[1], UIParent, savedPoint[2], savedPoint[3], savedPoint[4])
	else
		f:SetPoint("CENTER", UIParent, "CENTER", 220, 40)
	end
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relPoint, x, y = self:GetPoint()
		XalsQuestCompassDB.whatsNewPoint = { point, relPoint, x, y }
	end)
	f:SetClampedToScreen(true)

	Brand.ApplyBackground(f)
	-- Inset 1 (flush against the true outer edge) - confirmed 2026-09-20 as
	-- a standalone window's outer border position.
	Brand.DrawBorder(f, 1)

	local data = W.WHATS_NEW
	Brand.Title(f, "What's New", 26, "TOP", f, "TOP", 0, -24)

	if Brand.MakeDiscordLink then
		local discordLink = Brand.MakeDiscordLink(f)
		discordLink:SetPoint("TOPRIGHT", f, "TOPRIGHT", -Brand.SAFE_MARGIN, -Brand.SAFE_MARGIN)
	end

	local verLine = Brand.FS(f, "Version " .. installedVersion .. (data.date and ("  ·  " .. data.date) or ""),
		"Fonts\\ARIALN.TTF", 12, "", Brand.DESC_COLOR[1], Brand.DESC_COLOR[2], Brand.DESC_COLOR[3])
	verLine:SetPoint("TOP", f, "TOP", 0, -58)
	verLine:SetJustifyH("CENTER")

	-- THE one header divider directly under this window's title - HEADER_COLOR
	-- (DrawHeaderDivider), not DIVIDER_COLOR like every other divider.
	Brand.DrawHeaderDivider(f, 30, 78, FW - 60)

	-- Stone/scroll dividers are taller, so the text starts a little lower.
	local y = 92 + Brand.StyleLayout().bodyDrop
	if data.intro and data.intro ~= "" then
		local intro = Brand.FS(f, data.intro, "Fonts\\ARIALN.TTF", 12, "",
			Brand.BODY_COLOR[1], Brand.BODY_COLOR[2], Brand.BODY_COLOR[3])
		intro:SetPoint("TOPLEFT", f, "TOPLEFT", 30, -y)
		intro:SetWidth(FW - 60)
		intro:SetJustifyH("LEFT")
		intro:SetWordWrap(true)
		y = y + (intro:GetStringHeight() or 14) + 14
	end

	for _, section in ipairs(data.sections or {}) do
		local head = Brand.FS(f, section.heading, "Fonts\\ARIALN.TTF", 13, "OUTLINE",
			Brand.HEADER_COLOR[1], Brand.HEADER_COLOR[2], Brand.HEADER_COLOR[3])
		head:SetPoint("TOPLEFT", f, "TOPLEFT", 30, -y)
		y = y + 20

		for _, item in ipairs(section.items or {}) do
			local bullet = Brand.FS(f, "-  " .. item, "Fonts\\ARIALN.TTF", 12, "",
				Brand.BODY_COLOR[1], Brand.BODY_COLOR[2], Brand.BODY_COLOR[3])
			bullet:SetPoint("TOPLEFT", f, "TOPLEFT", 36, -y)
			bullet:SetWidth(FW - 76)
			bullet:SetJustifyH("LEFT")
			bullet:SetWordWrap(true)
			y = y + (bullet:GetStringHeight() or 14) + 6
		end
		y = y + 10
	end

	local closeBtn = Brand.MakeButton(f, "Got it", 110, 28, function()
		f:Hide()
	end)
	closeBtn:SetPoint("BOTTOM", f, "BOTTOM", 0, 18)

	f:SetHeight(math.min(y + 56, MAX_FH))

	return f
end

-- Called from ADDON_LOADED - checks the version and shows the splash only
-- when it's genuinely changed since this player last saw it.
function W:CheckAndShow()
	local installed = GetInstalledVersion()
	if not installed then return end

	local db = XalsQuestCompassDB
	if not db then return end

	if db.lastSeenVersion ~= installed then
		db.lastSeenVersion = installed
		local ok, frame = pcall(BuildFrame, installed)
		if ok and frame then frame:Show() end
	end
end
