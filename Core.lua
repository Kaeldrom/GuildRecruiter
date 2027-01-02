-- Guild Recruiter: find players, message the ones you like, invite the ones who say yes.
-- Every search, whisper, channel post and invite is one click by you. Nothing is sent in the background.
local R = {}
GuildRecruiter = R
R.version = "1.2.1"

local DAY = 86400
R.REPLY_WINDOW = 30 * DAY     -- a whisper from someone we messaged counts as a reply for this long
R.WAVE_GAP = 2 * 3600         -- a break this long starts a new wave
R.POST_GAP = 5 * 60           -- shortest time between posts to the same channel
R.POST_WINDOW = 30 * 60       -- a stranger's whisper this soon after a post counts as a reply to it
R.SEARCH_GAP = 5              -- the game ignores searches made faster than this
R.WHO_CAP = 49                -- the game returns about 50 players at most

R.found = {}                  -- people from recent searches, by key
R.queue = {}                  -- narrower searches still to run

local DEFAULTS = { min = 10, max = 60, class = "", zone = "", channel = "" }
local TEMPLATES = {
    whispers = {
        "Hey {first}! {guild} is recruiting active players for a friendly, casual guild. Would you like to join?",
        "", "",
    },
    post = "<{guild}> is recruiting! Friendly, casual guild, all levels and classes welcome. Whisper me for an invite!",
    welcome = "Welcome to {guild}, {first}!",
}

---------------------------------------------------------------- helpers
local function safe(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end
R.Safe = safe
function R.Now() return time() end

function R.Print(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff66ddffGuild Recruiter|r: " .. tostring(msg)) end

function R.Short(name)
    if type(name) ~= "string" then return nil end
    return (name:gsub("%-[^%s%-]+$", ""))
end

function R.Key(name)
    local s = R.Short(name)
    return s and s:lower()
end

function R.First(name) return (name or ""):match("^(%S+)") or name end

-- Turn a GlobalStrings format ("%s has joined the guild.") into a Lua pattern.
function R.Pattern(fmt)
    if type(fmt) ~= "string" or fmt == "" then return nil end
    local p = fmt:gsub("%%%d%$", "%%"):gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%s", "(.+)")
    return "^" .. p .. "$"
end

-- How many people are waiting for you, on the side tab itself.
function R.Badge()
    local b = R.page.sideTab
    if not b then return end
    local n = R.CanUse() and select(2, R.Replies()) or 0
    b.count:SetText(n > 0 and tostring(n) or "")
end

function R.Refresh()
    if not R.page then return end
    R.Badge()
    R.page:Refresh()
end

function R.GuildName()
    if not IsInGuild or not IsInGuild() then return nil end
    local name = GetGuildInfo("player")
    if not safe(name) or name == "" then return nil end
    return name
end

-- Forever names are "First Surname", and the unit APIs return the halves separately.
function R.Me()
    local first, surname = (UnitNameUnmodified or UnitName)("player")
    if not safe(first) then return nil end
    if safe(surname) and type(surname) == "string" and surname ~= "" and not first:find(" ", 1, true) then
        return first .. " " .. surname
    end
    return first
end

---------------------------------------------------------------- who may use it
-- The guild master, officers, and any rank with "Officer" or "Recruiter" in its name.
-- Officers are ranks that can read and write officer chat, so renamed officer ranks work too.
R.LOCKED = "Guild Recruiter is for the guild master, officers and recruiter ranks."

function R.RankAllowed(rank, index)
    if index == 0 then return true end
    local name = safe(rank) and type(rank) == "string" and rank:lower() or ""
    if name:find("officer", 1, true) or name:find("recruiter", 1, true) then return true end
    if safe(index) and type(index) == "number" and C_GuildInfo and C_GuildInfo.GuildControlGetRankFlags then
        local ok, flags = pcall(C_GuildInfo.GuildControlGetRankFlags, index + 1)
        if ok and type(flags) == "table" and safe(flags[3]) and safe(flags[4]) and flags[3] and flags[4] then return true end
    end
    return false
end

function R.CanUse()
    if not R.GuildName() then return false end
    local _, rank, index = GetGuildInfo("player")
    return R.RankAllowed(rank, index)
end

function R.Locked()
    if R.CanUse() then return false end
    R.Print(R.GuildName() and R.LOCKED or "You are not in a guild.")
    return true
end

local roster
function R.AskRoster()
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
end

local function readRoster()
    roster = {}
    for i = 1, GetNumGuildMembers and GetNumGuildMembers() or 0 do
        local name, rank, index = GetGuildRosterInfo(i)
        if safe(name) and type(name) == "string" and name ~= "" then roster[R.Key(name)] = { rank = rank, index = index } end
    end
end

function R.RosterReady()
    if not roster or not next(roster) then readRoster() end
    return next(roster) ~= nil
end

function R.MemberAllowed(name)
    if not R.RosterReady() then return false end
    local m = roster[R.Key(name)]
    if m and R.RankAllowed(m.rank, m.index) then return true end
    if not m then R.AskRoster() end      -- joined moments ago, perhaps
    return false
end

---------------------------------------------------------------- saved data
function R.DB()
    GuildRecruiterDB = GuildRecruiterDB or { guilds = {} }
    return GuildRecruiterDB
end

function R.G()
    local name = R.GuildName()
    if not name then return nil end
    local db = R.DB()
    local g = db.guilds[name]
    if not g then
        g = { people = {}, waves = {}, posts = {} }
        db.guilds[name] = g
    end
    if not R.imported and type(BannerCallDB) == "table" then
        R.imported = true
        R.Import(g, name)
    end
    g.search = g.search or {}
    g.allowed = g.allowed or {}     -- players taken off the lists again, so an older block can't come back
    g.void = g.void or {}           -- whispers that never arrived
    g.sync = g.sync or {}           -- how far we've caught up with each recruiter
    for k, v in pairs(DEFAULTS) do if g.search[k] == nil then g.search[k] = v end end
    if not g.text then
        g.text = { whispers = {}, post = TEMPLATES.post, welcome = TEMPLATES.welcome }
        for i, t in ipairs(TEMPLATES.whispers) do g.text.whispers[i] = t end
        if g.importedText then g.text.whispers[1] = g.importedText; g.importedText = nil end
    end
    return g, name
end

-- Carry over who Banner Call already messaged, who asked not to be, and the message in use.
function R.Import(g, guild)
    local bc = BannerCallDB
    if type(bc) ~= "table" or type(bc.scopes) ~= "table" then return 0 end
    local n, tail = 0, ":" .. guild:lower()
    for scope, s in pairs(bc.scopes) do
        if type(scope) == "string" and scope:sub(-#tail) == tail and type(s) == "table" then
            for key, c in pairs(type(s.contacts) == "table" and s.contacts or {}) do
                local at = type(c) == "table" and tonumber(c.at)
                if at and at > 0 or (type(c) == "table" and c.dnc) then
                    local name = type(c.name) == "string" and c.name or key
                    local k = R.Key(name)
                    if not g.people[k] then
                        g.people[k] = { name = name, t = at or 0, u = R.Now(), by = type(c.owner) == "string" and c.owner or nil,
                                        dnc = c.dnc and (at or R.Now()) or nil, old = true, mine = true }
                        n = n + 1
                    end
                end
            end
            if type(s.message) == "string" and s.message ~= "" and #s.message <= 255 then g.importedText = s.message end
        end
    end
    g.imported = (g.imported or 0) + n
    return n
end

function R.Person(g, name)
    local key = R.Key(name)
    local p = g.people[key]
    if not p then
        p = { name = R.Short(name) }
        g.people[key] = p
    end
    return p, key
end

-- The time to record for something done now: always later than the moment this player was last allowed again.
function R.Stamp(g, key)
    local a = g.allowed[key]
    return math.max(R.Now(), a and a.t + 1 or 0)
end

---------------------------------------------------------------- waves
function R.Wave(g, create)
    local w = g.waves[#g.waves]
    local t = R.Now()
    if w and not w.done and t - w.last < R.WAVE_GAP then
        if create then w.last = t end
        return w
    end
    if not create then return nil end
    w = { id = (w and w.id or 0) + 1, t = t, last = t, sent = 0, failed = 0, replies = 0, invites = 0, joins = 0, posts = 0 }
    g.waves[#g.waves + 1] = w
    while #g.waves > 300 do table.remove(g.waves, 1) end
    return w
end

function R.EndWave(g)
    local w = R.Wave(g)
    if w then w.done = true end
    R.Refresh()
end

local function waveOf(g, p)
    for i = #g.waves, 1, -1 do if g.waves[i].id == p.wave then return g.waves[i] end end
end

local function count(g, p, field, by)
    local w = waveOf(g, p)
    if w then w[field] = math.max(0, w[field] + (by or 1)) end
end

---------------------------------------------------------------- text
function R.Fill(template, name, guild)
    local t = (template or ""):gsub("[\r\n]+", " ")
    local values = { name = name or "", first = R.First(name) or "", guild = guild or "" }
    return (t:gsub("{(%a+)}", function(k) return values[k:lower()] end))
end

-- What goes out over chat: a lone | has to be doubled, and 255 bytes is the limit.
function R.Encode(text)
    text = text:gsub("|", "||")
    if text:match("^%s*$") then return nil, "That message is empty. Write it on the Messages tab." end
    if #text > 255 then return nil, "That message is too long by " .. (#text - 255) .. " characters. Shorten it on the Messages tab." end
    return text
end

function R.CanChat()
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local locked = C_ChatInfo.InChatMessagingLockdown()
        if safe(locked) and locked then return false, "Chat is locked right now. Try again in a moment." end
    end
    return true
end

local function send(text, kind, target)
    local fn = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    fn(text, kind, nil, target)
end

-- Take the messages in use in turn, so their results can be compared fairly.
function R.NextMessage(g)
    local sent, best = {}, nil
    for _, p in pairs(g.people) do if p.msg then sent[p.msg] = (sent[p.msg] or 0) + 1 end end
    for i, t in ipairs(g.text.whispers) do
        if not t:match("^%s*$") and (not best or (sent[i] or 0) < (sent[best] or 0)) then best = i end
    end
    return best
end

---------------------------------------------------------------- searching
function R.Query(q)
    local s = q.min .. "-" .. q.max
    if q.class and q.class ~= "" then s = s .. ' c-"' .. q.class .. '"' end
    if q.zone and q.zone ~= "" then s = s .. ' z-"' .. q.zone .. '"' end
    if q.race then s = s .. ' r-"' .. q.race .. '"' end
    if q.name then s = s .. ' n-"' .. q.name .. '"' end
    return s
end

function R.Classes()
    local out = {}
    for _, f in ipairs({ "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR" }) do
        out[#out + 1] = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[f]) or (f:sub(1, 1) .. f:sub(2):lower())
    end
    return out
end

-- Changing the filters starts a fresh list.
function R.ResetSearch()
    R.found, R.queue, R.searched = {}, {}, false
end

function R.Search()
    if R.Locked() then return false end
    local g = R.G()
    if not g or not C_FriendList or not C_FriendList.SendWho then return false end
    local t = R.Now()
    if R.searchAt and t - R.searchAt < R.SEARCH_GAP then return false end
    local q = table.remove(R.queue, 1)
    if not q then
        local s = g.search
        local max = GetMaxPlayerLevel and GetMaxPlayerLevel() or 60
        local lo = math.max(1, math.min(max, tonumber(s.min) or 1))
        local hi = math.max(lo, math.min(max, tonumber(s.max) or max))
        q = { min = lo, max = hi, class = s.class, zone = s.zone }
    end
    for k, f in pairs(R.found) do if t - f.seen > 15 * 60 then R.found[k] = nil end end
    R.searchAt, R.pending = t, q
    if C_FriendList.SetWhoToUi then C_FriendList.SetWhoToUi(true) end      -- results to us, not to chat
    C_FriendList.SendWho(R.Query(q))
    if C_Timer then
        C_Timer.After(R.SEARCH_GAP, R.Refresh)
        C_Timer.After(8, function()
            if R.pending == q then
                R.pending = nil
                if C_FriendList.SetWhoToUi then C_FriendList.SetWhoToUi(false) end
                R.note = "The game didn't answer that search. Try again."
                R.Refresh()
            end
        end)
    end
    R.Refresh()
    return true
end

-- The races /who can find: our side's usual four, plus any others seen in results.
R.races = {}
function R.Races()
    local out, have = {}, {}
    local function add(n) if n and n ~= "" and not have[n] then have[n] = true; out[#out + 1] = n end end
    local horde = UnitFactionGroup and UnitFactionGroup("player") == "Horde"
    for _, r in ipairs(horde and { { 2, "Orc" }, { 5, "Undead" }, { 6, "Tauren" }, { 8, "Troll" } }
        or { { 1, "Human" }, { 3, "Dwarf" }, { 4, "Night Elf" }, { 7, "Gnome" } }) do
        local info = C_CreatureInfo and C_CreatureInfo.GetRaceInfo and C_CreatureInfo.GetRaceInfo(r[1])
        add(info and info.raceName or r[2])
    end
    local seen = {}
    for n in pairs(R.races) do seen[#seen + 1] = n end
    table.sort(seen)
    for _, n in ipairs(seen) do add(n) end
    return out
end

-- A full page of results means there are more people: queue narrower searches for the next clicks.
-- By level, then race, then letters in the name. Never by class, so every page has all classes in it.
function R.Split(q)
    local out = {}
    local function narrow(k, v, k2, v2)
        local n = {}
        for a, b in pairs(q) do n[a] = b end
        n[k] = v
        if k2 then n[k2] = v2 end
        out[#out + 1] = n
    end
    if q.max > q.min then
        local mid = math.floor((q.min + q.max) / 2)
        narrow("min", q.min, "max", mid)
        narrow("min", mid + 1, "max", q.max)
    elseif not q.race then
        for _, r in ipairs(R.Races()) do narrow("race", r) end
    elseif not q.name then
        for _, v in ipairs({ "a", "e", "i", "o", "u" }) do narrow("name", v) end
    end
    return out
end

-- Anyone without a Whisper button goes below those with one. Only done when a search comes in or a
-- heading is clicked, so rows don't move under the mouse while whispering.
function R.Settle()
    for _, f in pairs(R.found) do f.low = f.sent and 2 or f.failed and 1 or 0 end
end

function R.OnWho()
    local q = R.pending
    if not q then return end
    R.pending = nil
    if C_FriendList.SetWhoToUi then C_FriendList.SetWhoToUi(false) end
    local shown, total = C_FriendList.GetNumWhoResults()
    if not safe(shown) then return end
    total = safe(total) and total or shown
    local t, fresh = R.Now(), 0
    for i = 1, shown do
        local w = C_FriendList.GetWhoInfo(i)
        if type(w) == "table" and safe(w.fullName) and w.fullName ~= "" and safe(w.fullGuildName) then
            local key = R.Key(w.fullName)
            if safe(w.raceStr) and w.raceStr and w.raceStr ~= "" then R.races[w.raceStr] = true end
            if w.fullGuildName == "" then
                if not R.found[key] then fresh = fresh + 1 end
                R.found[key] = { name = R.Short(w.fullName), lvl = safe(w.level) and w.level or 0, class = safe(w.filename) and w.filename or nil,
                                 className = safe(w.classStr) and w.classStr or "", zone = safe(w.area) and w.area or "", seen = t }
            else
                R.found[key] = nil
            end
        end
    end
    if shown >= R.WHO_CAP or total > shown then
        for _, s in ipairs(R.Split(q)) do R.queue[#R.queue + 1] = s end
    end
    R.Settle()
    R.searched = true
    R.note = fresh .. (fresh == 1 and " new player" or " new players") .. " without a guild from the last search"
    R.Refresh()
end

-- People worth showing, plus how many were left out because someone already messaged them.
function R.Candidates()
    local g = R.G()
    local out, hidden = {}, 0
    if not g then return out, 0 end
    local me = R.Key(R.Me())
    for key, f in pairs(R.found) do
        local p = g.people[key]
        local contacted = p and (p.dnc or p.joinedAt or p.invitedAt or p.t)
        if key == me then     -- never offer yourself
        elseif contacted and (p.dnc or not f.sent) then hidden = hidden + 1
        else out[#out + 1] = f end
    end
    local s = R.sort or "level"
    table.sort(out, function(a, b)
        if (a.low or 0) ~= (b.low or 0) then return (a.low or 0) < (b.low or 0) end
        if s == "level" and a.lvl ~= b.lvl then return a.lvl > b.lvl end
        if s == "class" and a.className ~= b.className then return a.className < b.className end
        if s == "zone" and a.zone ~= b.zone then return a.zone < b.zone end
        return a.name < b.name
    end)
    return out, hidden
end

---------------------------------------------------------------- whispering
-- Why this player can't be whispered, if they can't.
local function taken(g, name)
    local p = g.people[R.Key(name)]
    if p and (p.dnc or p.t or p.invitedAt or p.joinedAt) then
        return name .. (p.dnc and " is on the never-contact list, so the addon won't send them a recruiting message. You can still whisper them yourself." or " was already contacted" .. (p.by and " by " .. p.by or "") .. ".")
    end
end

-- With other recruiters around, tell them first and wait a second, in case they clicked the same player.
function R.Whisper(f)
    if R.Locked() then return false end
    local g = R.G()
    if not g or f.sent or f.claim then return false end
    local why = taken(g, f.name)
    local by = not why and R.ClaimedBy and R.ClaimedBy(R.Key(f.name))
    if by then why = by .. " is already whispering " .. f.name .. "." end
    why = why or R.CloudHold and R.CloudHold()
    if why then R.Print(why) return false end
    if not R.HasPeers or not R.HasPeers() then return R.Deliver(f) end
    f.claim = true
    R.Claim(f.name)
    C_Timer.After(1, function()
        if not f.claim then return end
        f.claim = nil
        R.Deliver(f)
        R.Refresh()
    end)
    R.Refresh()
    return true
end

function R.Deliver(f)
    local g, guild = R.G()
    if not g or f.sent or R.Locked() then return false end
    local ok, why = R.CanChat()
    if not ok then R.Print(why) return false end
    local key = R.Key(f.name)
    why = taken(g, f.name)
    if why then R.Print(why) return false end
    local i = R.NextMessage(g)
    if not i then R.Print("Write a recruitment message on the Messages tab first.") return false end
    local text, bad = R.Encode(R.Fill(g.text.whispers[i], f.name, guild))
    if not text then R.Print(bad) return false end
    send(text, "WHISPER", f.name)
    local w = R.Wave(g, true)
    w.sent = w.sent + 1
    g.people[key] = { name = f.name, class = f.class, lvl = f.lvl, t = R.Stamp(g, key), u = R.Now(), by = R.Me(), msg = i, wave = w.id, src = "whisper", mine = true }
    f.sent, f.failed = true, nil
    if R.Share then R.Share("C", f.name, g.people[key].t, R.Me()) end
    R.Refresh()
    return true
end

local function patterns(names)
    local out = {}
    for _, n in ipairs(names) do
        local p = R.Pattern(_G[n])
        if p then out[#out + 1] = p end
    end
    return out
end

local function match(msg, names)
    for _, p in ipairs(patterns(names)) do
        local a = msg:match(p)
        if a then return a end
    end
end

function R.OnSystem(msg)
    if not safe(msg) or type(msg) ~= "string" then return end
    local g = R.G()
    if not g then return end
    local t = R.Now()
    local name = match(msg, { "ERR_CHAT_PLAYER_NOT_FOUND_S" })
    if name then
        if R.DropPeer then R.DropPeer(name) end
        local key = R.Key(name)
        local p = g.people[key]
        -- They had logged off: take the whisper back so they can be messaged another day.
        if p and p.src == "whisper" and not p.reply and p.t and t - p.t < 15 then
            count(g, p, "sent", -1); count(g, p, "failed")
            g.people[key] = nil
            if R.found[key] then R.found[key].sent, R.found[key].failed = nil, true end
            g.void[key] = { name = p.name, t = p.t, u = t }
            if R.Share then R.Share("X", p.name, p.t) end
            R.Refresh()
        end
        return
    end
    name = match(msg, { "ERR_GUILD_INVITE_S" })
    if name then
        local p = R.Person(g, name)
        if not p.invitedAt then count(g, p, "invites") end
        p.invitedAt, p.asked, p.declined = t, nil, nil
        R.Refresh()
        return
    end
    name = match(msg, { "ERR_GUILD_DECLINE_S", "ERR_GUILD_DECLINE_AUTO_S" })
    if name then
        local p = g.people[R.Key(name)]
        if p then p.declined = t; R.Refresh() end
        return
    end
    name = match(msg, { "ERR_ALREADY_IN_GUILD_S", "ERR_ALREADY_INVITED_TO_GUILD_S" })
    if name then
        local p = g.people[R.Key(name)]
        if p and p.asked then p.asked, p.taken = nil, t; R.Refresh() end
        return
    end
    name = match(msg, { "ERR_GUILD_JOIN_S" })
    if name then
        local p = g.people[R.Key(name)]
        if p and not p.joinedAt and not p.dnc then
            p.joinedAt, p.hide = t, nil
            count(g, p, "joins")
            R.Refresh()
        end
    end
end

---------------------------------------------------------------- replies
local function known(name, guid)
    if safe(guid) and guid then
        if C_FriendList and C_FriendList.IsFriend and C_FriendList.IsFriend(guid) then return true end
        if IsGuildMember and IsGuildMember(guid) then return true end
    end
    return false
end

function R.OnWhisper(msg, author, guid)
    if not safe(msg) or not safe(author) or type(author) ~= "string" or not R.CanUse() then return end
    local g = R.G()
    if not g then return end
    local t, key = R.Now(), R.Key(author)
    local p = g.people[key]
    if p and (p.joinedAt or p.dnc) then return end
    local ours = p and p.src and p.t and t - p.t < R.REPLY_WINDOW
    if not ours then
        -- A stranger whispering soon after a channel post is probably answering it.
        if not g.lastPost or t - g.lastPost > R.POST_WINDOW or known(author, guid) then return end
        local w = R.Wave(g, true)
        p = { name = R.Short(author), t = R.Stamp(g, key), u = t, by = R.Me(), wave = w.id, src = "post", mine = true }
        g.people[key] = p
        if R.Share then R.Share("C", p.name, p.t, p.by) end
    end
    if not p.reply then count(g, p, "replies") end
    p.reply, p.replyAt, p.hide = msg:sub(1, 200), t, nil
    if not p.class and safe(guid) and guid and GetPlayerInfoByGUID then
        local ok, _, class = pcall(GetPlayerInfoByGUID, guid)
        if ok and safe(class) then p.class = class end
    end
    R.Refresh()
end

-- Everyone who still needs something from you, newest first.
function R.Replies()
    local g, out = R.G(), {}
    if not g then return out, 0 end
    local waiting = 0
    for _, p in pairs(g.people) do
        if (p.reply or p.invitedAt) and p.src and not p.dnc and not p.hide then
            out[#out + 1] = p
            if not p.joinedAt and not p.invitedAt and not p.taken then waiting = waiting + 1 end
        end
    end
    table.sort(out, function(a, b)
        local x, y = a.joinedAt or a.replyAt or a.invitedAt or 0, b.joinedAt or b.replyAt or b.invitedAt or 0
        if x ~= y then return x > y end
        return a.name < b.name
    end)
    return out, waiting
end

function R.DoNotContact(p)
    if R.Locked() then return end
    local g = R.G()
    p.dnc, p.dncBy, p.hide, p.mine = R.Stamp(g, R.Key(p.name)), R.Me(), true, true
    p.t, p.u, p.from = p.t or p.dnc, R.Now(), nil
    if R.Share then R.Share("D", p.name, p.dnc, p.dncBy) end
    R.Refresh()
end

function R.Allow(name)
    local g = R.G()
    local p = g and g.people[R.Key(name)]
    if not p or R.Locked() then return false end
    -- Never earlier than what it undoes, even if the other recruiter's clock was ahead of ours.
    local t = math.max(R.Now(), p.t or 0, p.dnc or 0)
    R.ApplyAllow(g, R.Key(name), p.name, t, R.Me())
    if R.Share then R.Share("A", p.name, t, R.Me()) end
    R.Refresh()
    return true
end

-- Everyone on the never-contact list, newest first.
function R.Blocked()
    local g, out = R.G(), {}
    for _, p in pairs(g and g.people or {}) do if p.dnc then out[#out + 1] = p end end
    table.sort(out, function(a, b)
        if a.dnc ~= b.dnc then return a.dnc > b.dnc end
        return a.name < b.name
    end)
    return out
end

---------------------------------------------------------------- inviting and welcoming
function R.CanInvite() return not CanGuildInvite or CanGuildInvite() and true or false end

local function typeInvite(name)
    local open = (ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat
    if open then open("/ginvite " .. name) end
end

function R.Invite(p)
    if R.Locked() then return false end
    if not R.CanInvite() then R.Print("Your guild rank isn't allowed to invite people.") return end
    p.asked = R.Now()
    if R.DB().inviteBlocked == R.build then
        typeInvite(p.name)
    else
        R.trying = p
        local fn = (C_GuildInfo and C_GuildInfo.Invite) or GuildInvite
        fn(p.name)
        if C_Timer then C_Timer.After(1, function() if R.trying == p then R.trying = nil end end) else R.trying = nil end
    end
    R.Refresh()
end

-- If this version of the game won't let addons invite, put the command in the chat box instead.
function R.OnBlocked(addon)
    if addon ~= "GuildRecruiter" or not R.trying then return end
    local p = R.trying
    R.trying = nil
    R.DB().inviteBlocked = R.build
    R.Print("The game doesn't let addons send guild invites directly, so the command is in your chat box: just press Enter.")
    typeInvite(p.name)
end

function R.Welcome(p)
    if R.Locked() then return false end
    local g, guild = R.G()
    local ok, why = R.CanChat()
    if not g or not ok then R.Print(why or "You are not in a guild.") return end
    local text, bad = R.Encode(R.Fill(g.text.welcome, p.name, guild))
    if not text then R.Print(bad) return end
    send(text, "GUILD")
    p.welcomed, p.hide = R.Now(), true
    R.Refresh()
end

---------------------------------------------------------------- channel posts
function R.Channels()
    local out, list = {}, GetChannelList and { GetChannelList() } or {}
    for i = 1, #list, 3 do
        if safe(list[i + 1]) and type(list[i + 1]) == "string" then
            out[#out + 1] = { key = list[i + 1], label = list[i] .. ". " .. list[i + 1], id = list[i] }
        end
    end
    return out
end

-- The channel in use: the one picked before, otherwise the most likely place for recruiting.
function R.Channel(g)
    local list = R.Channels()
    for _, c in ipairs(list) do if c.key == g.search.channel then return c end end
    for _, want in ipairs({ "recruit", "world", "lookingforgroup", "general" }) do
        for _, c in ipairs(list) do if c.key:lower():gsub("%s", ""):find(want, 1, true) then return c end end
    end
    return list[1]
end

function R.PostWait(g, c)
    local last = c and g.posts[c.key]
    return last and math.max(0, last + R.POST_GAP - R.Now()) or 0
end

function R.Post()
    if R.Locked() then return false end
    local g, guild = R.G()
    local c = g and R.Channel(g)
    if not c then R.Print("Join a chat channel first.") return false end
    if R.PostWait(g, c) > 0 then return false end
    local ok, why = R.CanChat()
    if not ok then R.Print(why) return false end
    local text, bad = R.Encode(R.Fill(g.text.post, nil, guild))
    if not text then R.Print(bad) return false end
    send(text, "CHANNEL", c.id)
    local t = R.Now()
    g.posts[c.key], g.lastPost = t, t
    local w = R.Wave(g, true)
    w.posts = w.posts + 1
    R.Refresh()
    return true
end

---------------------------------------------------------------- results
R.RANGES = { { key = "7d", label = "Last 7 days", span = 7 * DAY }, { key = "30d", label = "Last 30 days", span = 30 * DAY },
             { key = "all", label = "All time" } }

function R.Results(g, key)
    local from = 0
    for _, r in ipairs(R.RANGES) do if r.key == key and r.span then from = R.Now() - r.span end end
    local s = { sent = 0, failed = 0, replies = 0, invites = 0, joins = 0, posts = 0, answered = 0, waves = {}, msgs = {} }
    for i = #g.waves, 1, -1 do
        local w = g.waves[i]
        if w.t >= from then
            s.waves[#s.waves + 1] = w
            for _, f in ipairs({ "sent", "failed", "replies", "invites", "joins", "posts" }) do s[f] = s[f] + w[f] end
        end
    end
    for i = 1, 3 do s.msgs[i] = { sent = 0, replies = 0, joins = 0 } end
    for _, p in pairs(g.people) do
        local m = p.msg and s.msgs[p.msg]
        if m and (p.t or 0) >= from then
            m.sent = m.sent + 1
            if p.reply then m.replies = m.replies + 1; s.answered = s.answered + 1 end
            if p.joinedAt then m.joins = m.joins + 1 end
        end
    end
    return s
end

function R.Percent(a, b) return b > 0 and math.floor(a / b * 100 + 0.5) .. "%" or "-" end

---------------------------------------------------------------- events
local f = CreateFrame("Frame")
R.events = f
f:SetScript("OnEvent", function(_, event, a, b, ...)
    if event == "PLAYER_LOGIN" then
        R.DB()
        R.build = GetBuildInfo and select(2, GetBuildInfo()) or "?"
        if R.StartSharing then R.StartSharing() end
    elseif event == "PLAYER_LOGOUT" then if R.CloudExport then R.CloudExport() end
    elseif event == "WHO_LIST_UPDATE" then R.OnWho()
    elseif event == "CHAT_MSG_SYSTEM" then R.OnSystem(a)
    elseif event == "CHAT_MSG_WHISPER" then R.OnWhisper(a, b, (select(10, ...)))      -- 12th argument is the GUID
    elseif event == "CHAT_MSG_ADDON" then if R.OnShare then R.OnShare(a, b, ...) end
    elseif event == "ADDON_ACTION_FORBIDDEN" or event == "ADDON_ACTION_BLOCKED" then R.OnBlocked(a)
    elseif event == "GUILD_ROSTER_UPDATE" then roster = nil; if R.Hello then R.Hello() end
    elseif event == "PLAYER_GUILD_UPDATE" then roster = nil; if R.Hello then R.Hello() end R.Refresh() end
end)
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LOGOUT", "WHO_LIST_UPDATE", "CHAT_MSG_SYSTEM", "CHAT_MSG_WHISPER", "CHAT_MSG_ADDON",
                     "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED", "PLAYER_GUILD_UPDATE", "GUILD_ROSTER_UPDATE" }) do
    f:RegisterEvent(e)
end

SLASH_GUILDRECRUITER1 = "/recruit"
SlashCmdList.GUILDRECRUITER = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    if cmd:lower() == "allow" and rest ~= "" then
        R.Print(R.Allow(rest) and (rest .. " can be messaged again.") or ("No record of " .. rest .. "."))
    elseif cmd:lower() == "noconnect" then
        local g = R.G()
        if g then g.usedCloud = nil; R.Print("OK, no more reminders about Connect.") R.Refresh() end
    elseif cmd == "" then
        if R.Locked() then return end
        local ok, why = R.page:OpenWindow()
        if not ok then R.Print(why) end
    else
        R.Print("/recruit - open | /recruit allow <name> - forget someone so they can be messaged again")
    end
end
