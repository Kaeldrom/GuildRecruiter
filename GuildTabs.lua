-- GuildTabs: extra side tabs inside the Guild & Communities window, plus the widgets their pages share.
-- The same file ships in every addon that uses it; the newest version wins and they share one set of tabs.
-- A page covers the content area to the right of the guild list. Blizzard's own display modes and fields are
-- never written to, which keeps the window untainted.
local VERSION = 4
GuildTabs = GuildTabs or { version = 0, pages = {} }
local T = GuildTabs
if T.version >= VERSION then return end
T.version = VERSION

local ROW_H = 20
T.PAGE_W, T.PAGE_H = 606, 324      -- usable area inside the inset
T.BLUE, T.ORANGE = { 0.224, 0.529, 0.898 }, { 0.851, 0.349, 0.149 }
local BLUE, ORANGE = T.BLUE, T.ORANGE
local WHITE = "Interface\\Buttons\\WHITE8X8"

---------------------------------------------------------------- small builders
local function text(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function button(parent, label, w, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(label)
    b:SetScript("OnClick", onClick)
    return b
end

local function editbox(parent, w)
    local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    e:SetSize(w, 20)
    e:SetAutoFocus(false)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return e
end

local function solid(parent, layer, r, g, b, a)
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    t:SetTexture(WHITE)
    t:SetVertexColor(r, g, b, a or 1)
    return t
end

local function tooltip(owner, fn)
    owner:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        fn(self, GameTooltip)
        GameTooltip:Show()
    end)
    owner:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function dropdown(parent, w, options, get, set)
    local d = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
    d:SetWidth(w)
    d:SetupMenu(function(_, root)
        for _, o in ipairs(type(options) == "function" and options() or options) do
            root:CreateRadio(o.label, function(k) return get() == k end, set, o.key)
        end
    end)
    return d
end

-- A dark panel with a gold heading.
local function card(parent, w, h, title)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(w, h)
    local bg = solid(c, "BACKGROUND", 0, 0, 0, 0.5)
    bg:SetAllPoints()
    local line = solid(c, "BORDER", 0.45, 0.36, 0.18, 0.6)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", c, "TOPLEFT", 0, 0)
    line:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, 0)
    if title then
        c.title = text(c, "GameFontNormalSmall")
        c.title:SetPoint("TOPLEFT", c, "TOPLEFT", 8, -7)
        c.title:SetText(title)
    end
    return c
end

-- A scrolling list with fixed rows and Blizzard's slim scroll bar.
function T.List(parent, w, rows, build, fill, empty)
    local L = { rows = {}, data = {}, offset = 0, count = rows }
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(w, rows * ROW_H)
    L.box = box
    for i = 1, rows do
        local r = build(box, i)
        r:SetSize(w - 18, ROW_H)
        r:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -(i - 1) * ROW_H)
        if i % 2 == 0 then r.stripe:Show() else r.stripe:Hide() end
        L.rows[i] = r
    end
    L.empty = text(box, "GameFontDisable", "CENTER")
    L.empty:SetPoint("CENTER", box, "CENTER", 0, 10)
    L.empty:SetWidth(w - 30)
    L.empty:SetWordWrap(true)
    L.emptyText = empty or "Nothing here yet."

    local bar = CreateFrame("EventFrame", nil, box, "MinimalScrollBar")
    bar:SetPoint("TOPRIGHT", box, "TOPRIGHT", -3, -2)
    bar:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 2)
    bar:SetHideIfUnscrollable(true)
    L.bar = bar
    bar:RegisterCallback("OnScroll", function(_, pct)
        local v = math.floor((pct or 0) * L:Max() + 0.5)
        if v ~= L.offset then L.offset = v; L:Refresh() end
    end, L)
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(_, d) L:Scroll(-(d or 0) * 3) end)

    function L:Max() return math.max(0, #self.data - self.count) end
    function L:Sync()
        local max = self:Max()
        self.bar:SetVisibleExtentPercentage(#self.data > 0 and math.min(1, self.count / #self.data) or 1)
        self.bar:SetPanExtentPercentage(max > 0 and math.min(1, 3 / max) or 0)
        self.bar:SetScrollPercentage(max > 0 and self.offset / max or 0, true)
    end
    function L:Scroll(n)
        self.offset = math.max(0, math.min(self:Max(), self.offset + n))
        self:Sync()
        self:Refresh()
    end
    function L:SetData(d)
        self.data = d or {}
        self.offset = math.max(0, math.min(self.offset, self:Max()))
        self:Sync()
        self:Refresh()
    end
    function L:Refresh()
        self.empty:SetText(#self.data == 0 and self.emptyText or "")
        for i, r in ipairs(self.rows) do
            local item = self.data[self.offset + i]
            if item then fill(r, item, self.offset + i); r:Show() else r:Hide() end
        end
    end
    return L
end

local function rowBase(parent)
    local r = CreateFrame("Button", nil, parent)
    r.stripe = solid(r, "BACKGROUND", 1, 1, 1, 0.035)
    r.stripe:SetAllPoints()
    r.sel = solid(r, "BORDER", 1, 0.82, 0, 0.2)
    r.sel:SetAllPoints()
    r.sel:Hide()
    r.hl = solid(r, "HIGHLIGHT", 1, 1, 1, 0.08)
    r.hl:SetAllPoints()
    return r
end

local function setSelected(r, on)
    if on then r.sel:Show() else r.sel:Hide() end
end

local function cell(r, x, w, justify, font)
    local fs = text(r, font, justify)
    fs:SetPoint("LEFT", r, "LEFT", x, 0)
    fs:SetWidth(w)
    return fs
end

local function header(parent, x, y, w, label, onClick)
    local b = CreateFrame("Button", nil, parent, "ColumnDisplayButtonShortTemplate")
    b:SetSize(w, 19)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b:SetText(label)
    if onClick then b:SetScript("OnClick", onClick) else b:EnableMouse(false) end
    return b
end

-- A small column chart. bars = { { up =, down =, tip = function(tt) end, label = "text" or nil } }
function T.Columns(parent, w, h, title, max)
    local c = card(parent, w, h, title)
    c.cols = {}
    local left, bottom, top = 8, 18, 38
    local plotW, plotH = w - 16, h - bottom - top
    c.base = solid(c, "ARTWORK", 0.55, 0.52, 0.45, 0.7)
    c.base:SetHeight(1)
    for i = 1, max do
        local b = CreateFrame("Button", nil, c)
        b.hl = solid(b, "HIGHLIGHT", 1, 1, 1, 0.08); b.hl:SetAllPoints()
        b.up = solid(b, "ARTWORK", BLUE[1], BLUE[2], BLUE[3])
        b.down = solid(b, "ARTWORK", ORANGE[1], ORANGE[2], ORANGE[3])
        b.value = text(b, "GameFontHighlightSmall", "CENTER")
        b.label = text(c, "GameFontDisableSmall", "CENTER")
        tooltip(b, function(self, tt) if self.tip then self.tip(tt) end end)
        b:Hide(); b.label:Hide()
        c.cols[i] = b
    end
    c.none = text(c, "GameFontDisableSmall", "CENTER")
    c.none:SetPoint("CENTER", c, "CENTER", 0, -4)

    function c:SetBars(bars, empty)
        local hiUp, hiDown, best = 0, 0, nil
        for i, b in ipairs(bars) do
            if (b.up or 0) > hiUp then hiUp = b.up; best = i end
            hiDown = math.max(hiDown, b.down or 0)
        end
        local total = hiUp + hiDown
        self.none:SetText(total == 0 and (empty or "Nothing in this period") or "")
        local scale = total > 0 and plotH / total or 0
        local baseY = bottom + math.floor(hiDown * scale + 0.5)
        self.base:ClearAllPoints()
        self.base:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", left, baseY)
        self.base:SetWidth(plotW)
        local slot = plotW / math.max(1, #bars)
        local bw = math.max(2, math.min(24, math.floor(slot) - 2))
        for i, col in ipairs(self.cols) do
            local b = bars[i]
            if b and total > 0 then
                local x = left + (i - 1) * slot
                col.tip = b.tip
                col:ClearAllPoints()
                col:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", x, bottom)
                col:SetSize(slot, plotH)
                local uh, dh = math.floor((b.up or 0) * scale + 0.5), math.floor((b.down or 0) * scale + 0.5)
                if (b.up or 0) > 0 then
                    col.up:ClearAllPoints()
                    col.up:SetPoint("BOTTOM", col, "BOTTOM", 0, baseY - bottom + 1)
                    col.up:SetSize(bw, math.max(2, uh)); col.up:Show()
                else col.up:Hide() end
                if (b.down or 0) > 0 then
                    col.down:ClearAllPoints()
                    col.down:SetPoint("TOP", col, "BOTTOM", 0, baseY - bottom)
                    col.down:SetSize(bw, math.max(2, dh)); col.down:Show()
                else col.down:Hide() end
                col.value:ClearAllPoints()
                col.value:SetPoint("BOTTOM", col, "BOTTOM", 0, baseY - bottom + uh + 2)
                col.value:SetText((b.show or (i == best and hiDown == 0)) and (b.up or 0) > 0 and tostring(b.up) or "")
                col:Show()
                col.label:ClearAllPoints()
                if b.label then
                    -- keep the outer labels inside the card
                    if i == 1 and slot < 24 then col.label:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", left, 4)
                    elseif i == #bars and slot < 24 then col.label:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -left, 4)
                    else col.label:SetPoint("BOTTOM", self, "BOTTOMLEFT", x + slot / 2, 4) end
                    col.label:SetText(b.label); col.label:Show()
                else col.label:Hide() end
            else
                col:Hide(); col.label:Hide()
            end
        end
        if total == 0 then self.base:Hide() else self.base:Show() end
    end
    return c
end

local function legend(c, color, label, x)
    local sw = solid(c, "ARTWORK", color[1], color[2], color[3])
    sw:SetSize(8, 8)
    sw:SetPoint("TOPRIGHT", c, "TOPRIGHT", x, -9)
    local t = text(c)
    t:SetPoint("LEFT", sw, "RIGHT", 4, 0)
    t:SetText(label)
end

T.Text, T.Button, T.EditBox, T.Solid, T.Tooltip, T.Dropdown = text, button, editbox, solid, tooltip, dropdown
T.Card, T.RowBase, T.SetSelected, T.Cell, T.Header, T.Legend = card, rowBase, setSelected, cell, header, legend

---------------------------------------------------------------- pages
local SIDE_TABS = { "ChatTab", "RosterTab", "GuildBenefitsTab", "GuildInfoTab", "GuildPreferredPlaySettingsTab" }
local Page = {}
Page.__index = Page
T.PageMixin = Page

-- def = { name =, frameName =, icon =, order =, tabs = { { key, label }, ... }, build = function(page) end,
--         refresh = function(page) end, onShow = function(page) end,
--         onTab = function(page) end,   -- once the side tab exists
--         tabOff = function(key) end,   -- true: leave this sub-tab out
--         off = function() end }        -- true: no side tab at all
-- top = true puts the side tab above Blizzard's instead of below them.
-- A page with covers = "RosterTab" has no side tab of its own: it takes the place of what that Blizzard tab shows.
-- coverOff() returning true leaves Blizzard's version up, with a button (backLabel, onBack) to return to ours.
function T.NewPage(def)
    local p = setmetatable(def, Page)
    p.tab = p.tabs[1][1]
    p.tabDefs, p.tabs, p.pages = p.tabs, {}, {}
    T.pages[#T.pages + 1] = p
    table.sort(T.pages, function(a, b) return (a.order or 50) < (b.order or 50) end)
    T.Attach()
    return p
end

local function styleTab(b, on)
    if PanelTemplates_TabResize then PanelTemplates_TabResize(b, 0) end
    if on then
        if PanelTemplates_SelectTab then PanelTemplates_SelectTab(b) end
    elseif PanelTemplates_DeselectTab then PanelTemplates_DeselectTab(b) end
end

function Page:Build()
    if self.frame then return self.frame end
    local host = T.host
    if not host then return nil end
    local f = CreateFrame("Frame", self.frameName, host)
    self.frame = f
    f:Hide()
    f:SetPoint("TOPLEFT", host, "TOPLEFT", 186, -22)
    f:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -6, 4)
    f:SetFrameLevel(1300)      -- above the guild chat edit box, which sits at 1200
    f:EnableMouse(true)
    f:EnableMouseWheel(true)   -- so the chat underneath doesn't scroll
    f:SetScript("OnMouseWheel", function() end)
    f:SetScript("OnShow", function() if self.onShow then self:onShow() end self:Refresh() end)

    local bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", "REPEAT", "REPEAT")
    bg:SetHorizTile(true)
    bg:SetVertTile(true)
    bg:SetAllPoints()

    local inset = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
    inset:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -40)
    inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 22)
    self.inset = inset

    for _, t in ipairs(self.tabDefs) do
        local key = t[1]
        local b = CreateFrame("Button", nil, f, "PanelTopTabButtonTemplate")
        b:SetText(t[2])
        b:SetScript("OnClick", function()
            if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
            self:ShowTab(key)
        end)
        self.tabs[key] = b
        if #self.tabDefs == 1 then b:Hide() end

        local p = CreateFrame("Frame", nil, f)
        p:SetSize(T.PAGE_W, T.PAGE_H)
        p:SetPoint("TOPLEFT", inset, "TOPLEFT", 6, -6)
        p.tools = CreateFrame("Frame", nil, p)      -- filters, level with the tabs
        p.tools:SetSize(280, 30)
        p.tools:SetPoint("BOTTOMRIGHT", inset, "TOPRIGHT", -4, 4)
        p:Hide()
        self.pages[key] = p
    end

    self.foot = text(f, "GameFontDisableSmall")
    self.foot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 8, 5)
    self.foot:SetWidth(596)
    self:build()
    self:ShowTab(self.tab)
    return f
end

-- Lays out the sub-tabs that are switched on. Returns key, or the first one that's on if key isn't.
function Page:LayoutTabs(key)
    local prev, first, found
    for _, t in ipairs(self.tabDefs) do
        local b = self.tabs[t[1]]
        if self.tabOff and self.tabOff(t[1]) then b:Hide()
        else
            b:ClearAllPoints()
            if prev then b:SetPoint("BOTTOMLEFT", prev, "BOTTOMRIGHT", 1, 0)
            else b:SetPoint("BOTTOMLEFT", self.inset, "TOPLEFT", 8, -2) end
            if #self.tabDefs > 1 then b:Show() end
            prev, first, found = b, first or t[1], found or t[1] == key
        end
    end
    return found and key or first or key
end

function Page:ShowTab(key)
    key = self:LayoutTabs(key)
    self.tab = key
    for k, p in pairs(self.pages) do
        if k == key then p:Show() else p:Hide() end
        styleTab(self.tabs[k], k == key)
    end
    self:Refresh()
end

function Page:SetTabText(key, label)
    local b = self.tabs[key]
    if b and b:GetText() ~= label then
        b:SetText(label)
        styleTab(b, self.tab == key)
    end
end

function Page:Refresh()
    if self.frame and self.frame:IsShown() then self:refresh() end
end

function Page:IsOpen() return self.frame ~= nil and self.frame:IsShown() end

---------------------------------------------------------------- opening, closing and placing
local function uncheckBlizzard()
    for _, k in ipairs(SIDE_TABS) do
        local t = T.host[k]
        if t then t:SetChecked(false) end
    end
    local over = T.current and T.current.covers
    if over and T.host[over] then T.host[over]:SetChecked(true) end
end

-- Blizzard draws the guild chat's scroll bar in the HIGH strata, above everything else in the window,
-- so it would show through a page and swallow clicks. Drop it to the window's own strata meanwhile.
local function lowerChatBar(lower)
    local bar = T.host.Chat and T.host.Chat.ScrollBar
    if bar then bar:SetFrameStrata(lower and T.host:GetFrameStrata() or "HIGH") end
end

function Page:Open(tab)
    if not T.host or not self:Build() then return end
    if tab then self.tab = tab end
    if T.current and T.current ~= self then
        T.current.frame:Hide()
        if T.current.sideTab then T.current.sideTab:SetChecked(false) end
    end
    T.current = self
    if T.host.ChatEditBox then T.host.ChatEditBox:ClearFocus() end
    if T.host.GuildMemberDetailFrame then T.host.GuildMemberDetailFrame:Hide() end
    uncheckBlizzard()
    if self.sideTab then self.sideTab:SetChecked(true) end
    lowerChatBar(true)
    self.frame:Show()
    self:ShowTab(self.tab)
end

function T.Close()
    local p = T.current
    if not p then return end
    T.current = nil
    p.frame:Hide()
    if p.sideTab then p.sideTab:SetChecked(false) end
    lowerChatBar(false)
    local mode, applicants = T.host.displayMode, T.host:IsShowingApplicantList()
    for _, k in ipairs(SIDE_TABS) do
        local t = T.host[k]
        if t then t:SetChecked((t.displayMode ~= nil and t.displayMode == mode) or (k == "RosterTab" and applicants) or false) end
    end
end

-- When Blizzard shows a tab one of our pages covers, put our page on top.
function T.Cover()
    local host = T.host
    local isGuild = host.GuildInfoTab and host.GuildInfoTab:IsShown()
    for _, p in ipairs(T.pages) do
        local b = p.covers and host[p.covers]
        if b then
            local match = isGuild and b.displayMode ~= nil and b.displayMode == host.displayMode and not host:IsShowingApplicantList()
            local off = p.coverOff and p.coverOff()
            if match and off and not T.current then
                if not p.back then
                    p.back = button(host, p.backLabel, 150, function() p.onBack(); T.Cover() end)
                    p.back:SetFrameLevel(510)
                    p.back:SetPoint("TOPRIGHT", host, "TOPRIGHT", -200, -29)
                end
                p.back:Show()
            elseif p.back then p.back:Hide() end
            if match and not off and not T.current then p:Open() end
        end
    end
end

-- Blizzard's other side tabs hang from the Chat tab, so moving that one moves them all.
local function hangChat(under)
    local host, chat = T.host, T.host.ChatTab
    if not chat or T.chatUnder == under then return end
    T.chatUnder = under
    chat:ClearAllPoints()
    if under then chat:SetPoint("TOPLEFT", under, "BOTTOMLEFT", 0, -20)
    else chat:SetPoint("TOPLEFT", host, "TOPRIGHT", 0, -36) end      -- where Blizzard has it
end

-- Runs after Blizzard lays out its own side tabs: ours go above the first or below the last, and only for your guild.
function T.Place()
    local host = T.host
    local isGuild = host.GuildInfoTab and host.GuildInfoTab:IsShown()
    if not isGuild then T.Close() end
    local first, last
    for _, k in ipairs(SIDE_TABS) do if host[k] and host[k]:IsShown() then last = host[k] end end
    for _, p in ipairs(T.pages) do
        local b = p.sideTab
        if b then
            local off = p.off and p.off()
            if off and T.current == p then T.Close() end
            if isGuild and not off then
                b:ClearAllPoints()
                if not p.top then
                    b:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -20)
                    last = b
                else
                    if first then b:SetPoint("TOPLEFT", first, "BOTTOMLEFT", 0, -20)
                    else b:SetPoint("TOPLEFT", host, "TOPRIGHT", 0, -36) end
                    first = b
                end
                b:Show()
            else
                b:Hide()
            end
        end
    end
    hangChat(first)
    if T.current then uncheckBlizzard() end
    T.Cover()
end

function T.Attach()
    local host = CommunitiesFrame
    if not host then return end
    T.host = host
    for _, p in ipairs(T.pages) do
        if not p.sideTab and not p.covers then
            local b = CreateFrame("CheckButton", nil, host, "RightSideTabTemplate")
            b:SetFrameLevel(510)       -- same as Blizzard's side tabs
            b.tooltip = p.name
            b.Icon:SetTexture(p.icon)
            b.count = text(b, "NumberFontNormal", "RIGHT")
            b.count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 2)
            b:Hide()
            b:SetScript("OnClick", function()
                if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
                p:Open()
            end)
            p.sideTab = b
            if p.onTab then p:onTab() end
        end
    end
    if not T.hooked then
        T.hooked = true
        -- Any of Blizzard's tabs, or its minimise button, calls SetDisplayMode, even when the mode doesn't change.
        hooksecurefunc(host, "SetDisplayMode", function() T.Close(); T.Cover() end)
        hooksecurefunc(host, "UpdateCommunitiesTabs", function() T.Place() end)
    end
    T.Place()
end

-- Open the guild window on this page. Returns false and a reason if it can't.
function Page:OpenWindow(tab)
    if not CommunitiesFrame and C_AddOns and C_AddOns.LoadAddOn then C_AddOns.LoadAddOn("Blizzard_Communities") end
    T.Attach()
    if not CommunitiesFrame then return false, "The guild window isn't available right now." end
    if not CommunitiesFrame:IsShown() then
        if InCombatLockdown and InCombatLockdown() then return false, "You can't open the guild window in combat." end
        ShowUIPanel(CommunitiesFrame)
    end
    if not (self.sideTab or CommunitiesFrame.GuildInfoTab):IsShown() then
        return false, "Pick your guild in the guild window (and expand it if it's minimised), then click the " .. self.name .. " tab on its right edge."
    end
    self:Open(tab)
    return true
end

if not T.watcher then
    T.watcher = CreateFrame("Frame")
    T.watcher:RegisterEvent("ADDON_LOADED")
    T.watcher:RegisterEvent("PLAYER_LOGIN")
    T.watcher:SetScript("OnEvent", function(_, event, name)
        if event == "PLAYER_LOGIN" or name == "Blizzard_Communities" then T.Attach() end
    end)
end
