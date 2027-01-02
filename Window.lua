-- Guild Recruiter's page in the guild window: Find players, Replies, Messages and Results.
local R = GuildRecruiter
local T = GuildTabs
local UI = {}
R.UI = UI

local PAGE_W = T.PAGE_W
local text, button, editbox, solid, tooltip = T.Text, T.Button, T.EditBox, T.Solid, T.Tooltip
local card, rowBase, cell, header = T.Card, T.RowBase, T.Cell, T.Header

UI.range = "30d"

local function dropdown(p, w, options, get, set)
    return T.Dropdown(p, w, options, get, function(k) set(k); R.Refresh() end)
end

local function classColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

local function ago(t)
    local s = math.max(0, R.Now() - (t or 0))
    if s < 60 then return "now" end
    if s < 3600 then return math.floor(s / 60) .. "m ago" end
    if s < 86400 then return math.floor(s / 3600) .. "h ago" end
    return math.floor(s / 86400) .. "d ago"
end

local function plural(n, one, many) return n .. " " .. (n == 1 and one or many or one .. "s") end

local function menu(owner, title, items)
    if not MenuUtil then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(title)
        for _, i in ipairs(items) do root:CreateButton(i[1], i[2]) end
    end)
end

---------------------------------------------------------------- find players
-- Read the filter boxes; a change starts a fresh list.
function UI.ApplyFilters()
    local g = R.G()
    if not g then return end
    local s, changed = g.search, false
    local function set(k, v) if s[k] ~= v then s[k] = v; changed = true end end
    local lo = math.max(1, math.min(100, tonumber(UI.minBox:GetText()) or s.min))
    local hi = math.max(1, math.min(100, tonumber(UI.maxBox:GetText()) or s.max))
    set("min", math.min(lo, hi))
    set("max", math.max(lo, hi))
    set("zone", (UI.zoneBox:GetText():gsub('"', ""):match("^%s*(.-)%s*$")))
    if changed then R.ResetSearch(); R.note = nil end
end

function UI.BuildFind(p)
    local function label(t, x)
        local l = text(p, "GameFontNormalSmall")
        l:SetPoint("LEFT", p, "TOPLEFT", x, -13)
        l:SetText(t)
    end
    local function box(x, w, digits)
        local e = editbox(p, w)
        e:SetPoint("LEFT", p, "TOPLEFT", x, -13)
        if digits then e:SetNumeric(true); e:SetMaxLetters(3) end
        e:SetScript("OnEditFocusLost", function() UI.ApplyFilters(); R.Refresh() end)
        return e
    end
    label("Levels", 4)
    UI.minBox = box(50, 28, true)
    label("to", 84)
    UI.maxBox = box(103, 28, true)
    label("Class", 145)
    UI.classDrop = dropdown(p, 112, function()
        local o = { { key = "", label = "Any class" } }
        for _, c in ipairs(R.Classes()) do o[#o + 1] = { key = c, label = c } end
        return o
    end, function() local g = R.G(); return g and g.search.class end, function(k)
        local g = R.G()
        if g and g.search.class ~= k then g.search.class = k; R.ResetSearch(); R.note = nil end
    end)
    UI.classDrop:SetPoint("LEFT", p, "TOPLEFT", 180, -13)
    label("Zone", 306)
    UI.zoneBox = box(343, 126)
    UI.searchButton = button(p, "Search", 122, function() UI.ApplyFilters(); R.Search() end)
    UI.searchButton:SetPoint("RIGHT", p, "TOPLEFT", PAGE_W - 2, -13)
    tooltip(UI.searchButton, function(_, tt)
        tt:AddLine("Search")
        tt:AddLine("Looks for online players without a guild. The game returns about 50 players at a time, so when there are more, keep clicking to work through them.", 1, 1, 1, true)
    end)

    local function sort(k) return function() R.sort = k; R.Settle(); R.Refresh() end end
    header(p, 0, -29, 158, "Player", sort("name"))
    header(p, 158, -29, 52, "Level", sort("level"))
    header(p, 210, -29, 96, "Class", sort("class"))
    header(p, 306, -29, 188, "Zone", sort("zone"))
    header(p, 494, -29, 94, "")

    UI.findList = T.List(p, PAGE_W, 12, function(b)
        local r = rowBase(b)
        r.name = cell(r, 8, 146)
        r.lvl = cell(r, 166, 40)
        r.class = cell(r, 218, 84)
        r.zone = cell(r, 314, 176)
        r.send = button(r, "Whisper", 84, function() if r.f then R.Whisper(r.f) end end)
        r.send:SetSize(84, 18)
        r.send:SetPoint("RIGHT", r, "RIGHT", -4, 0)
        r.done = text(r, "GameFontDisableSmall", "CENTER")
        r.done:SetPoint("CENTER", r.send, "CENTER", 0, 0)
        tooltip(r.send, function(_, tt)
            local g, guild = R.G()
            local i = g and R.NextMessage(g)
            tt:AddLine("Whisper " .. (r.f and r.f.name or ""))
            tt:AddLine(i and R.Fill(g.text.whispers[i], r.f and r.f.name, guild) or "Write a message on the Messages tab first.", 1, 1, 1, true)
        end)
        r:RegisterForClicks("RightButtonUp")
        r:SetScript("OnClick", function()
            local f = r.f
            if not f then return end
            menu(r, f.name, { { "Never contact", function()
                local g = R.G()
                if g then R.DoNotContact((R.Person(g, f.name))) end
            end } })
        end)
        tooltip(r, function(self, tt)
            if not self.f then return end
            tt:AddLine(self.f.name, classColor(self.f.class))
            tt:AddLine("Right-click for more", 0.6, 0.6, 0.6)
        end)
        return r
    end, function(r, f)
        r.f = f
        r.name:SetText(f.name)
        r.name:SetTextColor(classColor(f.class))
        r.name:SetAlpha(f.sent and 0.6 or 1)
        r.lvl:SetText(tostring(f.lvl))
        r.class:SetText(f.className)
        r.zone:SetText(f.zone)
        if f.sent then
            r.send:Hide()
            r.done:SetText("Sent")
        else
            r.send:Show()
            r.send:SetText(f.claim and "Checking..." or f.failed and "Offline, retry" or "Whisper")
            r.done:SetText("")
        end
    end)
    UI.findList.box:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -49)

    -- the wider push: one post to a chat channel
    local bar = card(p, PAGE_W, 30)
    bar:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -294)
    local l = text(bar, "GameFontNormalSmall")
    l:SetPoint("LEFT", bar, "LEFT", 8, 0)
    l:SetText("Post to a channel")
    UI.channelDrop = dropdown(bar, 190, function()
        local o = R.Channels()
        if #o == 0 then o[1] = { key = "", label = "No channels joined" } end
        return o
    end, function()
        local g = R.G()
        local c = g and R.Channel(g)
        return c and c.key or ""
    end, function(k)
        local g = R.G()
        if g then g.search.channel = k end
    end)
    UI.channelDrop:SetPoint("LEFT", bar, "LEFT", 112, 0)
    UI.postButton = button(bar, "Post", 122, function() R.Post() end)
    UI.postButton:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
    tooltip(UI.postButton, function(_, tt)
        local g, guild = R.G()
        tt:AddLine("Post recruitment message")
        if g then tt:AddLine(R.Fill(g.text.post, nil, guild), 1, 1, 1, true) end
        tt:AddLine("Once every 5 minutes per channel, so it doesn't become spam.", 0.6, 0.6, 0.6, true)
    end)
    UI.postNote = text(bar, "GameFontDisableSmall")
    UI.postNote:SetPoint("LEFT", bar, "LEFT", 314, 0)
    UI.postNote:SetWidth(158)

    local wait = 0
    p:SetScript("OnUpdate", function(_, dt)
        wait = wait + (dt or 0)
        if wait >= 1 then wait = 0; UI.RefreshButtons() end
    end)
end

-- The parts that count down, updated every second while the page is open.
function UI.RefreshButtons()
    local g = R.G()
    if not g then return end
    local left = R.searchAt and R.SEARCH_GAP - (R.Now() - R.searchAt) or 0
    UI.searchButton:SetEnabled(left <= 0 and not R.pending)
    UI.searchButton:SetText(R.pending and "Searching..." or left > 0 and "Wait " .. left .. "s"
        or #R.queue > 0 and "Search more (" .. #R.queue .. ")" or R.searched and "Search again" or "Search")
    local c = R.Channel(g)
    local hold = R.PostWait(g, c)
    UI.postButton:SetEnabled(c ~= nil and hold <= 0)
    UI.postButton:SetText(hold > 0 and string.format("Wait %d:%02d", math.floor(hold / 60), hold % 60) or "Post")
    local last = c and g.posts[c.key]
    UI.postNote:SetText(last and "Last posted " .. ago(last) or "")
end

function UI.RefreshFind(g)
    if not UI.minBox:HasFocus() then UI.minBox:SetText(tostring(g.search.min)) end
    if not UI.maxBox:HasFocus() then UI.maxBox:SetText(tostring(g.search.max)) end
    if not UI.zoneBox:HasFocus() then UI.zoneBox:SetText(g.search.zone) end
    if UI.classDrop.GenerateMenu then UI.classDrop:GenerateMenu() end
    if UI.channelDrop.GenerateMenu then UI.channelDrop:GenerateMenu() end
    local list, hidden = R.Candidates()
    UI.findList.emptyText = not R.searched and "Choose who you're looking for, then click Search."
        or #R.queue > 0 and "Nobody new yet. Click Search more to keep looking."
        or "Nobody new without a guild matches. Try other levels, or search again later."
    UI.findList:SetData(list)
    UI.RefreshButtons()
    local parts = {}
    if R.note then parts[#parts + 1] = R.note end
    if hidden > 0 then parts[#parts + 1] = hidden .. " already contacted, not shown" end
    local w = R.Wave(g)
    if w then
        parts[#parts + 1] = "This wave: " .. w.sent .. " whispered, " .. plural(w.replies, "reply", "replies") .. ", " .. w.joins .. " joined"
    end
    local state, cloud = R.CloudState()
    if state == "down" then table.insert(parts, 1, "|cffff4444Shared list NOT syncing since " .. date("%d %b %H:%M", cloud) .. "|r")
    elseif state == "off" then table.insert(parts, 1, "|cffff4444Connect is off|r")
    elseif state == "old" then parts[#parts + 1] = "|cffff9933Shared list from " .. date("%H:%M", cloud) .. ", /reload for the latest|r"
    elseif state then parts[#parts + 1] = "Shared list from " .. date("%H:%M", cloud) end
    R.page.foot:SetText(table.concat(parts, "  -  "))
end

---------------------------------------------------------------- replies
local function whisperBack(p)
    local tell = (ChatFrameUtil and ChatFrameUtil.SendTell) or ChatFrame_SendTell
    if tell then tell(p.name) end
end

function UI.BuildReplies(p)
    header(p, 0, 0, 138, "Player")
    header(p, 138, 0, 232, "Their message")
    header(p, 370, 0, 60, "When")
    header(p, 430, 0, 158, "")
    UI.replyList = T.List(p, PAGE_W, 15, function(b)
        local r = rowBase(b)
        r.name = cell(r, 8, 126)
        r.msg = cell(r, 146, 220)
        r.when = cell(r, 378, 50, "LEFT", "GameFontDisableSmall")
        r.act = button(r, "Invite", 70, function()
            local x = r.p
            if not x then return end
            if x.joinedAt then R.Welcome(x) else R.Invite(x) end
        end)
        r.act:SetSize(70, 18)
        r.act:SetPoint("LEFT", r, "LEFT", 432, 0)
        r.state = text(r, "GameFontDisableSmall", "CENTER")
        r.state:SetPoint("CENTER", r.act, "CENTER", 0, 0)
        r.talk = button(r, "Reply", 52, function() if r.p then whisperBack(r.p) end end)
        r.talk:SetSize(52, 18)
        r.talk:SetPoint("LEFT", r.act, "RIGHT", 2, 0)
        r.x = button(r, "X", 24, function() if r.p then r.p.hide = true; R.Refresh() end end)
        r.x:SetSize(24, 18)
        r.x:SetPoint("LEFT", r.talk, "RIGHT", 2, 0)
        tooltip(r.x, function(_, tt)
            tt:AddLine("Remove from this list")
            tt:AddLine("They come back if they whisper you again.", 1, 1, 1, true)
        end)
        r:RegisterForClicks("RightButtonUp")
        r:SetScript("OnClick", function()
            local x = r.p
            if not x then return end
            menu(r, x.name, { { "Invite to guild", function() R.Invite(x) end },
                              { "Whisper", function() whisperBack(x) end },
                              { "Never contact again", function() R.DoNotContact(x) end } })
        end)
        tooltip(r, function(self, tt)
            local x = self.p
            if not x then return end
            tt:AddLine(x.name, classColor(x.class))
            if x.reply then tt:AddLine((x.reply:gsub("|", "||")), 1, 1, 1, true) end
            tt:AddLine(x.src == "post" and "Whispered you soon after a channel post" or "Replied to your whisper", 0.6, 0.6, 0.6)
            tt:AddLine("Right-click for more", 0.6, 0.6, 0.6)
        end)
        return r
    end, function(r, x)
        r.p = x
        r.name:SetText(x.name)
        r.name:SetTextColor(classColor(x.class))
        r.msg:SetText(((x.reply or "(no reply yet)"):gsub("|", "||")))
        r.when:SetText(ago(x.joinedAt or x.replyAt or x.invitedAt))
        local state
        if x.joinedAt then state = x.welcomed and "Joined"
        else state = x.declined and "Declined" or x.invitedAt and "Invited" or x.taken and "Has a guild" end
        if state then
            r.act:Hide()
            r.state:SetText(state)
        else
            r.act:Show()
            r.act:SetText(x.joinedAt and "Welcome" or "Invite")
            r.state:SetText("")
        end
    end, "Nobody has replied yet. People who whisper you back, or whisper you within 30 minutes of a channel post, show up here.")
    UI.replyList.box:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -20)
end

function UI.RefreshReplies()
    local list, waiting = R.Replies()
    UI.replyList:SetData(list)
    R.page.foot:SetText(not R.CanInvite() and "Your guild rank isn't allowed to invite people."
        or waiting > 0 and plural(waiting, "person", "people") .. " waiting for an answer" or "")
end

---------------------------------------------------------------- messages
function UI.BuildMessages(p)
    UI.boxes = {}
    local function whisper(i, label)
        return { label, function(t) return t.whispers[i] end, function(t, v) t.whispers[i] = v end }
    end
    local defs = {
        whisper(1, "Whisper 1"), whisper(2, "Whisper 2 (optional)"), whisper(3, "Whisper 3 (optional)"),
        { "Channel post", function(t) return t.post end, function(t, v) t.post = v end },
        { "Welcome, in guild chat when someone joins", function(t) return t.welcome end, function(t, v) t.welcome = v end },
    }
    for i, d in ipairs(defs) do
        local c = card(p, PAGE_W, 61, d[1])
        c:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -(i - 1) * 65)
        c.count = text(c, "GameFontDisableSmall", "RIGHT")
        c.count:SetPoint("TOPRIGHT", c, "TOPRIGHT", -8, -7)
        local e = CreateFrame("EditBox", nil, c)
        e:SetMultiLine(true)
        e:SetAutoFocus(false)
        e:SetFontObject("GameFontHighlightSmall")
        e:SetMaxLetters(255)
        e:SetSize(PAGE_W - 16, 38)
        e:SetPoint("TOPLEFT", c, "TOPLEFT", 8, -21)
        e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        e:SetScript("OnTextChanged", function(self, typed)
            local g = R.G()
            if g and typed then d[3](g.text, (self:GetText():gsub("[\r\n]+", " "))) end
            UI.CountMessage(i)
        end)
        c:EnableMouse(true)
        c:SetScript("OnMouseDown", function() e:SetFocus() end)
        c.edit, c.get = e, d[2]
        UI.boxes[i] = c
    end
end

-- Length as it would be sent, with a real name and guild filled in.
function UI.CountMessage(i)
    local g, guild = R.G()
    local c = UI.boxes[i]
    if not g or not c then return end
    local n = #(R.Fill(c.get(g.text), R.Me(), guild):gsub("|", "||"))
    c.count:SetText(n > 255 and "|cffff5533" .. n .. " / 255 too long|r" or n .. " / 255")
end

function UI.RefreshMessages(g)
    for i, c in ipairs(UI.boxes) do
        if not c.edit:HasFocus() and c.edit:GetText() ~= c.get(g.text) then c.edit:SetText(c.get(g.text)) end
        UI.CountMessage(i)
    end
    R.page.foot:SetText("{first} = their first name   {name} = full name   {guild} = your guild.   Whispers take turns, so Results can compare them.")
end

---------------------------------------------------------------- results
function UI.BuildResults(p)
    UI.rangeDrop = dropdown(p.tools, 130, R.RANGES, function() return UI.range end, function(k) UI.range = k end)
    UI.rangeDrop:SetPoint("RIGHT", p.tools, "RIGHT", -4, 0)
    UI.newWave = button(p.tools, "New wave", 84, function()
        local g = R.G()
        if g then R.EndWave(g) end
    end)
    UI.newWave:SetPoint("RIGHT", UI.rangeDrop, "LEFT", -8, 0)
    tooltip(UI.newWave, function(_, tt)
        tt:AddLine("New wave")
        tt:AddLine("Your next whisper or post starts a new wave. This also happens by itself after a 2 hour break.", 1, 1, 1, true)
    end)

    UI.tiles = {}
    local defs = {
        { "sent", "Whispered", "Players you whispered from the Find players list." },
        { "replies", "Replies", "People who whispered back, or whispered you soon after a channel post. The percentage is how many of your whispers were answered." },
        { "invites", "Invited", "Guild invites the game confirmed as sent." },
        { "joins", "Joined", "People you contacted who then joined the guild." },
        { "posts", "Channel posts", "Recruitment messages posted to chat channels." },
        { "failed", "Offline", "Players who had logged off before your whisper reached them. They can be contacted again." },
    }
    for i, d in ipairs(defs) do
        local c = card(p, 96, 50)
        c:SetPoint("TOPLEFT", p, "TOPLEFT", (i - 1) * 102, 0)
        c:EnableMouse(true)
        local l = text(c, "GameFontNormalSmall")
        l:SetPoint("TOPLEFT", c, "TOPLEFT", 7, -6)
        l:SetText(d[2])
        c.value = text(c, "GameFontHighlightLarge")
        c.value:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 7, 8)
        c.sub = text(c, "GameFontDisableSmall", "RIGHT")
        c.sub:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -6, 9)
        tooltip(c, function(_, tt) tt:AddLine(d[2]); tt:AddLine(d[3], 1, 1, 1, true) end)
        UI.tiles[d[1]] = c
    end

    UI.replyChart = T.Columns(p, 300, 112, "Replies by wave", 12)
    UI.replyChart:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -56)
    UI.joinChart = T.Columns(p, 300, 112, "Joined by wave", 12)
    UI.joinChart:SetPoint("TOPLEFT", p, "TOPLEFT", 306, -56)

    local x = 0
    for _, c in ipairs({ { "Wave", 112 }, { "Whispered", 72 }, { "Posts", 48 }, { "Replies", 56 }, { "Joined", 54 } }) do
        header(p, x, -174, c[2], c[1])
        x = x + c[2]
    end
    UI.waveList = T.List(p, 360, 6, function(b)
        local r = rowBase(b)
        r.when = cell(r, 8, 102)
        r.sent, r.posts = cell(r, 120, 60), cell(r, 192, 40)
        r.replies, r.joins = cell(r, 240, 48), cell(r, 296, 44)
        return r
    end, function(r, w)
        r.when:SetText(date("%d %b, %H:%M", w.t))
        r.sent:SetText(tostring(w.sent))
        r.posts:SetText(tostring(w.posts))
        r.replies:SetText(tostring(w.replies))
        r.joins:SetText(tostring(w.joins))
    end, "Your first whisper or channel post starts a wave.")
    UI.waveList.box:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -194)

    local m = card(p, 240, 140, "Which whisper works best")
    m:SetPoint("TOPLEFT", p, "TOPLEFT", 366, -174)
    for i, h in ipairs({ "Sent", "Replies", "Joined" }) do
        local l = text(m, "GameFontDisableSmall", "RIGHT")
        l:SetWidth(50)
        l:SetPoint("TOPRIGHT", m, "TOPRIGHT", -8 - (3 - i) * 52, -28)
        l:SetText(h)
    end
    UI.msgRows = {}
    for i = 1, 3 do
        local r = CreateFrame("Button", nil, m)
        r:SetSize(232, 24)
        r:SetPoint("TOPLEFT", m, "TOPLEFT", 4, -42 - (i - 1) * 26)
        r.hl = solid(r, "HIGHLIGHT", 1, 1, 1, 0.08)
        r.hl:SetAllPoints()
        r.name = cell(r, 4, 66)
        r.name:SetText("Whisper " .. i)
        r.sent, r.replies, r.joins = cell(r, 74, 50, "RIGHT"), cell(r, 126, 50, "RIGHT"), cell(r, 178, 50, "RIGHT")
        tooltip(r, function(_, tt)
            local g = R.G()
            tt:AddLine("Whisper " .. i)
            tt:AddLine(g and g.text.whispers[i] ~= "" and g.text.whispers[i] or "Not written yet.", 1, 1, 1, true)
        end)
        UI.msgRows[i] = r
    end
end

function UI.RefreshResults(g)
    if UI.rangeDrop.GenerateMenu then UI.rangeDrop:GenerateMenu() end
    UI.newWave:SetEnabled(R.Wave(g) ~= nil)
    local s = R.Results(g, UI.range)
    for k, c in pairs(UI.tiles) do
        c.value:SetText(tostring(s[k]))
        c.sub:SetText("")
    end
    UI.tiles.replies.sub:SetText(s.sent > 0 and R.Percent(s.answered, s.sent) or "")

    local rep, joi, n = {}, {}, math.min(12, #s.waves)
    for i = n, 1, -1 do       -- oldest on the left
        local w = s.waves[i]
        local label = (i == 1 or i == n or n <= 6) and date("%d %b", w.t) or nil
        local function tip(tt)
            tt:AddLine("Wave of " .. date("%d %b, %H:%M", w.t))
            tt:AddLine(w.sent .. " whispered, " .. plural(w.posts, "post"), 1, 1, 1)
            tt:AddLine(plural(w.replies, "reply", "replies") .. ", " .. w.joins .. " joined", 1, 1, 1)
        end
        rep[#rep + 1] = { up = w.replies, label = label, show = true, tip = tip }
        joi[#joi + 1] = { up = w.joins, label = label, show = true, tip = tip }
    end
    UI.replyChart:SetBars(rep, "No replies in this period")
    UI.joinChart:SetBars(joi, "Nobody has joined in this period")
    UI.waveList:SetData(s.waves)
    for i, r in ipairs(UI.msgRows) do
        local m = s.msgs[i]
        r.sent:SetText(tostring(m.sent))
        r.replies:SetText(R.Percent(m.replies, m.sent))
        r.joins:SetText(R.Percent(m.joins, m.sent))
    end
    R.page.foot:SetText((g.imported or 0) > 0
        and g.imported .. " players contacted through Banner Call were carried over, so they won't be messaged again." or "")
end

---------------------------------------------------------------- never contact
function UI.BuildBlocked(p)
    header(p, 0, 0, 200, "Player")
    header(p, 200, 0, 140, "Added by")
    header(p, 340, 0, 76, "When")
    header(p, 416, 0, 172, "")
    UI.blockedList = T.List(p, PAGE_W, 15, function(b)
        local r = rowBase(b)
        r.name = cell(r, 8, 188)
        r.by = cell(r, 208, 128)
        r.when = cell(r, 348, 64, "LEFT", "GameFontDisableSmall")
        r.allow = button(r, "Allow again", 96, function() if r.p then R.Allow(r.p.name) end end)
        r.allow:SetSize(96, 18)
        r.allow:SetPoint("RIGHT", r, "RIGHT", -4, 0)
        r.talk = button(r, "Whisper", 68, function() if r.p then whisperBack(r.p) end end)
        r.talk:SetSize(68, 18)
        r.talk:SetPoint("RIGHT", r.allow, "LEFT", -2, 0)
        tooltip(r.talk, function(_, tt)
            tt:AddLine("Whisper")
            tt:AddLine("Opens a normal whisper that you type yourself. They stay on this list.", 1, 1, 1, true)
        end)
        tooltip(r.allow, function(_, tt)
            tt:AddLine("Allow again")
            tt:AddLine("Takes them off every recruiter's list, so they can get recruiting messages again.", 1, 1, 1, true)
        end)
        return r
    end, function(r, x)
        r.p = x
        r.name:SetText(x.name)
        r.name:SetTextColor(classColor(x.class))
        r.by:SetText(x.dncBy or x.by or "Unknown")
        r.when:SetText(x.dnc > 0 and ago(x.dnc) or "")
    end, "Nobody is on this list. Right-click a player on the other pages and choose Never contact to stop recruiting messages to them. You can still whisper them yourself.")
    UI.blockedList.box:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -20)
end

function UI.RefreshBlocked()
    local list = R.Blocked()
    UI.blockedList:SetData(list)
    R.page.foot:SetText(#list > 0 and plural(#list, "player") .. " won't get recruiting messages. You can still whisper them yourself." or "")
end

-- Covers the page for ranks that don't recruit.
function UI.BuildLock(p)
    local l = CreateFrame("Frame", nil, p.frame)
    l:SetPoint("TOPLEFT", p.frame, "TOPLEFT", 0, 0)
    l:SetPoint("BOTTOMRIGHT", p.frame, "BOTTOMRIGHT", 0, 0)
    l:SetFrameLevel(1400)
    l:EnableMouse(true)
    solid(l, "BACKGROUND", 0.06, 0.06, 0.06, 1):SetAllPoints()
    l.text = text(l, "GameFontNormal", "CENTER")
    l.text:SetPoint("CENTER", l, "CENTER", 0, 20)
    l.text:SetWidth(420)
    l.text:SetWordWrap(true)
    l:Hide()
    UI.lock = l
end

---------------------------------------------------------------- the page
R.page = T.NewPage({
    name = "Guild Recruiter", frameName = "GuildRecruiterFrame", order = 20,
    icon = "Interface\\Icons\\INV_BannerPVP_01",
    tabs = { { "find", "Find players" }, { "replies", "Replies" }, { "messages", "Messages" }, { "results", "Results" }, { "blocked", "Never contact" } },
    onTab = function() if R.page then R.Badge() end end,
    build = function(p)
        UI.BuildFind(p.pages.find)
        UI.BuildReplies(p.pages.replies)
        UI.BuildMessages(p.pages.messages)
        UI.BuildResults(p.pages.results)
        UI.BuildBlocked(p.pages.blocked)
        UI.BuildLock(p)
    end,
    refresh = function(p)
        local g = R.G()
        if not g or not R.CanUse() then
            UI.lock.text:SetText(g and R.LOCKED or "You are not in a guild.")
            UI.lock:Show()
            return
        end
        UI.lock:Hide()
        local _, waiting = R.Replies()
        p:SetTabText("replies", waiting > 0 and "Replies (" .. waiting .. ")" or "Replies")
        if p.tab == "find" then UI.RefreshFind(g)
        elseif p.tab == "replies" then UI.RefreshReplies()
        elseif p.tab == "messages" then UI.RefreshMessages(g)
        elseif p.tab == "blocked" then UI.RefreshBlocked()
        else UI.RefreshResults(g) end
    end,
})
