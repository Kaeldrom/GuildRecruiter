-- Keeps the recruiters' lists the same: who has been whispered, who must never be contacted, and who was allowed again.
-- Every recruiter keeps a full copy and passes on what others missed. Recruiters who set up Connect (see the Connect
-- folder) also share through the guild's private database, so it works even when nobody is online together.
-- Only names, times and who did it are shared; replies and message texts stay with you.
--
-- Messages:  C contacted, D never contact, A allowed again, X whisper never arrived   (rows of name~time~by)
--            K about to whisper    Q;2 hello    P;time send me what's new since then    E;time that's everything
--            Q and q alone are 1.0's full catch-up, still answered.
local R = GuildRecruiter
local PREFIX = "GuildRecruit1"
local ANSWER_GAP = 600        -- answer the same person's old-style catch-up at most this often
local CLAIM_TIME = 10         -- how long someone else's "about to whisper" holds a player

local out, answered, asked, running = {}, {}, {}, false
local claims = {}             -- players other recruiters are about to whisper
R.outbox = out
R.peers = {}                  -- recruiters heard from this session

---------------------------------------------------------------- sending
-- 3 and 8 are throttles, 11 is the chat lockdown during encounters: try again a little later.
local function throttled(result) return result == 3 or result == 8 or result == 11 end

local function pump()
    local m = table.remove(out, 1)
    if not m then running = false return end
    local wait = 1
    if throttled(C_ChatInfo.SendAddonMessage(PREFIX, m.text, m.chan, m.target)) and (m.tries or 0) < 200 then
        m.tries = (m.tries or 0) + 1
        table.insert(out, 1, m)
        wait = 10
    end
    C_Timer.After(wait, pump)
end

local function canSend() return C_ChatInfo and C_ChatInfo.SendAddonMessage and C_Timer end

local function push(text, chan, target)
    if not canSend() then return end
    out[#out + 1] = { text = text, chan = chan, target = target }
    if not running then running = true; C_Timer.After(0, pump) end
end

-- News goes out at once instead of waiting behind a long catch-up.
local function pushNow(text)
    if not canSend() then return end
    if throttled(C_ChatInfo.SendAddonMessage(PREFIX, text, "GUILD")) then
        table.insert(out, 1, { text = text, chan = "GUILD" })
        if not running then running = true; C_Timer.After(1, pump) end
    end
end

-- They logged off: forget what was still waiting to go to them.
function R.DropPeer(name)
    local key = R.Key(name)
    R.peers[key] = nil
    for i = #out, 1, -1 do if out[i].target and R.Key(out[i].target) == key then table.remove(out, i) end end
end

local function row(name, t, by) return name .. "~" .. string.format("%d", t or 0) .. "~" .. (by or "") end

function R.Share(kind, name, t, by)
    if R.CanUse() then pushNow(kind .. ";" .. row(name, t, by)) end
end

-- Everything learned since a moment on our own clock (0 = everything), several names to a message.
function R.SendSince(target, since)
    local g = R.G()
    if not g then return end
    local skip = R.Key(target)
    local lists = { A = {}, X = {}, D = {}, C = {} }
    local function add(kind, x, name, t, by)
        if (x.u or 0) >= since and x.from ~= skip then table.insert(lists[kind], { name = name, t = t, by = by }) end
    end
    for _, p in pairs(g.people) do
        if p.dnc then add("D", p, p.name, p.dnc, p.dncBy or p.by)
        elseif p.t then add("C", p, p.name, p.t, p.by) end
    end
    for _, a in pairs(g.allowed) do add("A", a, a.name, a.t, a.by) end
    for _, v in pairs(g.void) do add("X", v, v.name, v.t) end
    for _, kind in ipairs({ "A", "X", "D", "C" }) do
        local list, line = lists[kind], kind
        table.sort(list, function(a, b) return a.t > b.t end)
        for _, x in ipairs(list) do
            local item = ";" .. row(x.name, x.t, x.by)
            if #line + #item > 250 then push(line, "WHISPER", target); line = kind end
            line = line .. item
        end
        if line ~= kind then push(line, "WHISPER", target) end
    end
end

---------------------------------------------------------------- merging: the newest decision about a player wins
local function allowedAfter(g, key, t)
    local a = g.allowed[key]
    return a and t <= a.t
end

local function contacted(g, key, name, t, by, from)
    if allowedAfter(g, key, t) or (g.void[key] and g.void[key].t == t) then return end
    local p = g.people[key]
    if p and p.t then return end
    if not p then
        p = { name = name }
        g.people[key] = p
    end
    p.t, p.by, p.u, p.from = t, p.by or by, R.Now(), from
end

local function blocked(g, key, name, t, by, from)
    if allowedAfter(g, key, t) then return end
    local p = g.people[key]
    if p and p.dnc then return end
    if not p then
        p = { name = name, by = by }
        g.people[key] = p
    end
    p.t = p.t or t
    p.dnc, p.dncBy, p.hide, p.u, p.from = t, by, true, R.Now(), from
end

function R.ApplyAllow(g, key, name, t, by, from)
    local a, p = g.allowed[key], g.people[key]
    if a and a.t >= t then return end
    g.allowed[key] = { name = name, t = t, by = by, u = R.Now(), from = from }
    if not p then return end
    if p.dnc and p.dnc > t then return end
    if p.t and p.t > t then p.dnc, p.dncBy = nil, nil else g.people[key] = nil end
end

local function neverArrived(g, key, name, t, from)
    if g.void[key] and g.void[key].t >= t then return end
    g.void[key] = { name = name, t = t, u = R.Now(), from = from }
    local p = g.people[key]
    if p and p.t == t and not p.mine and not p.dnc then g.people[key] = nil end
end

---------------------------------------------------------------- "I'm about to whisper them"
function R.HasPeers() return next(R.peers) ~= nil and canSend() and true or false end

function R.Claim(name) pushNow("K;" .. row(name, R.Now())) end

function R.ClaimedBy(key)
    local c = claims[key]
    return c and R.Now() - c.t < CLAIM_TIME and c.by or nil
end

local function onClaim(key, sender)
    claims[key] = { t = R.Now(), by = sender }
    local f = R.found[key]
    -- Both clicked at once: the name that comes first alphabetically goes ahead, so both sides agree.
    if f and f.claim and R.Key(sender) < R.Key(R.Me()) then
        f.claim = nil
        R.Print(sender .. " is already whispering " .. f.name .. ", so yours wasn't sent.")
    end
end

---------------------------------------------------------------- receiving
local function ask(sender)
    local key = R.Key(sender)
    asked[key] = R.Now()
    push("P;" .. string.format("%d", R.G().sync[key] or 0), "WHISPER", sender)
end

function R.OnShare(prefix, text, chan, sender)
    if prefix ~= PREFIX or not R.Safe(text) or not R.Safe(sender) then return end
    if chan ~= "GUILD" and chan ~= "WHISPER" then return end
    local from = R.Key(sender)
    -- Only recruiting ranks take part, whatever the other person's copy of the addon says.
    if from == R.Key(R.Me()) or not R.CanUse() or not R.MemberAllowed(sender) then return end
    local g = R.G()
    if not g then return end
    local kind, rest = text:match("^(%a);?(.*)$")
    local now, who = R.Now(), R.Short(sender)
    R.peers[from] = now
    if kind == "Q" and rest == "2" then
        ask(sender)
        return
    elseif kind == "Q" or kind == "q" then
        if answered[from] and now - answered[from] < ANSWER_GAP then return end
        answered[from] = now
        R.SendSince(sender, 0)
        if kind == "Q" then push("q", "WHISPER", sender) end
        return
    elseif kind == "P" then
        R.SendSince(sender, tonumber(rest) or 0)
        push("E;" .. string.format("%d", now), "WHISPER", sender)
        if not asked[from] or now - asked[from] > 60 then ask(sender) end
        return
    elseif kind == "E" then
        g.sync[from] = tonumber(rest) or g.sync[from]
        return
    end
    for item in rest:gmatch("[^;]+") do
        local name, t, by = item:match("^([^~]+)~(%d+)~?(.*)$")
        if name and #name <= 60 then
            name = R.Short(name)
            t = math.min(tonumber(t), now)
            if not by or by == "" or #by > 60 then by = who end
            local key = R.Key(name)
            if kind == "C" then contacted(g, key, name, t, by, from)
            elseif kind == "D" then blocked(g, key, name, t, by, from)
            elseif kind == "A" then R.ApplyAllow(g, key, name, t, by, from)
            elseif kind == "X" then neverArrived(g, key, name, t, from)
            elseif kind == "K" then onClaim(key, who) end
        end
    end
    R.Refresh()
end

---------------------------------------------------------------- the shared database
-- Connect writes GuildSync_Data\Data.lua while the game runs; the game reads it at login or /reload. It picks up
-- GuildRecruiterOut from the saved variables, which the game writes at logout or /reload.
local function eachShared(guild, fn)
    local d = GuildSyncData
    if type(d) ~= "table" or type(d.rows) ~= "table" or d.guild ~= guild then return end
    for _, x in ipairs(d.rows) do
        local kind, key, t, name, by = tostring(x):match("^recruit;(%a);([^;]*);(%d+);([^~]*)~?(.*)$")
        if kind then fn(kind, key, tonumber(t), name, by ~= "" and by or nil) end
    end
end

-- When the lists last came from the database, or nil without Connect.
function R.CloudTime()
    local d = GuildSyncData
    return type(d) == "table" and d.guild and d.guild == R.GuildName() and tonumber(d.t) or nil
end

-- Is the shared list any good? nil = never used Connect, else "ok", "old" (long since a /reload), "down" (Connect wasn't
-- keeping the file fresh when the game read it) or "off" (it used to be there). Connect rewrites the file every 10 minutes.
local loadedAt = R.Now()
function R.CloudState()
    local g = R.G()
    if not g then return nil end
    local t = R.CloudTime()
    if not t then return type(GuildSyncData) ~= "table" and g.usedCloud and "off" or nil end
    if loadedAt - t > 1800 then return "down", t end
    return R.Now() - t > 4 * 3600 and "old" or "ok", t
end

function R.CloudWarning()
    local state, t = R.CloudState()
    if state == "down" then
        return "The shared list hasn't synced since " .. date("%d %b %H:%M", t) .. ", so you can't see who other recruiters contacted since then. Wait a minute and type /reload. If this comes back, Connect isn't working."
    elseif state == "off" then
        return "Connect is off on this PC, so you only see what other recruiters did while you were both online. Open Connect.cmd to turn it on, or type /recruit noconnect if you don't want it."
    end
end

-- The first whisper is held back while the list can't be trusted. Clicking again sends it.
function R.CloudHold()
    if R.cloudAccepted then return nil end
    local why = R.CloudWarning()
    if not why then return nil end
    R.cloudAccepted = true
    return "|cffff4444Not sent.|r " .. why .. " Click Whisper again to send anyway."
end

function R.CloudImport()
    local g, guild = R.G()
    if not g or not R.CanUse() then return end
    if R.CloudTime() then g.usedCloud = true end
    R.cloudGuild = guild      -- the guild name is already gone when the game saves
    local rows, now = { A = {}, X = {}, D = {}, C = {} }, R.Now()
    eachShared(guild, function(kind, key, t, name, by)
        if rows[kind] and name ~= "" and t <= now + 600 then table.insert(rows[kind], { key = key, t = t, name = name, by = by }) end
    end)
    for _, x in ipairs(rows.A) do R.ApplyAllow(g, x.key, x.name, x.t, x.by, "cloud") end
    for _, x in ipairs(rows.X) do neverArrived(g, x.key, x.name, x.t, "cloud") end
    for _, x in ipairs(rows.D) do blocked(g, x.key, x.name, x.t, x.by, "cloud") end
    for _, x in ipairs(rows.C) do contacted(g, x.key, x.name, x.t, x.by, "cloud") end
end

-- Only what the database doesn't have yet.
function R.CloudExport()
    GuildRecruiterOut = nil
    local guild = R.cloudGuild
    local g = guild and R.DB().guilds[guild]
    if not g or type(GuildSyncData) ~= "table" then return end
    local have, list = {}, {}
    eachShared(guild, function(kind, key, t) have[kind .. key] = t end)
    local function add(kind, key, t, name, by)
        t = math.floor(tonumber(t) or 0)
        if name and #key <= 80 and not (name .. key .. (by or "")):find("[;~|%c]") and t > (have[kind .. key] or -1) then
            list[#list + 1] = string.format("GS1;%s;recruit;%s;%s;%d;%s~%s", guild, kind, key, t, name, by or "")
        end
    end
    for key, p in pairs(g.people) do
        if p.t then add("C", key, p.t, p.name, p.by) end
        if p.dnc then add("D", key, p.dnc, p.name, p.dncBy or p.by) end
    end
    for key, a in pairs(g.allowed or {}) do add("A", key, a.t, a.name, a.by) end
    for key, v in pairs(g.void or {}) do add("X", key, v.t, v.name) end
    GuildRecruiterOut = list
end

---------------------------------------------------------------- hello
-- Needs the guild name and roster, which arrive a little after logging in. Also runs when you're promoted.
local greeted = {}
function R.Hello()
    if not R.ready or not R.CanUse() or not R.RosterReady() then return end
    local _, guild = R.G()
    if greeted[guild] then return end
    greeted[guild] = true
    R.CloudImport()
    local why = R.CloudWarning()
    if why then R.Print("|cffff4444" .. why .. "|r") end
    push("Q;2", "GUILD")
end

function R.StartSharing()
    if not C_ChatInfo or not C_ChatInfo.RegisterAddonMessagePrefix then return end
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    R.AskRoster()
    C_Timer.After(12, function() R.ready = true; R.Hello(); R.Refresh() end)
end
