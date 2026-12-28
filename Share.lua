-- Tells other recruiters in the guild who has already been contacted, so nobody is whispered twice.
-- Only names, times and "never contact" flags are shared; replies and messages stay with you.
local R = GuildRecruiter
local PREFIX = "GuildRecruit1"
local KEEP = 60 * 86400       -- how far back a full catch-up goes
local MAX_ROWS = 800
local ANSWER_GAP = 600        -- answer the same person's catch-up request at most this often

local out, answered, running = {}, {}, false
R.outbox = out

local function pump()
    local m = table.remove(out, 1)
    if not m then running = false return end
    local result = C_ChatInfo.SendAddonMessage(PREFIX, m.text, m.chan, m.target)
    local wait = 1
    -- 3 and 8 are throttles, 11 is the chat lockdown during encounters: try again a little later.
    if (result == 3 or result == 8 or result == 11) and (m.tries or 0) < 10 then
        m.tries = (m.tries or 0) + 1
        table.insert(out, 1, m)
        wait = 10
    end
    C_Timer.After(wait, pump)
end

local function push(text, chan, target)
    if not C_ChatInfo or not C_ChatInfo.SendAddonMessage or not C_Timer then return end
    out[#out + 1] = { text = text, chan = chan, target = target }
    if not running then running = true; C_Timer.After(0, pump) end
end

local function row(p, t) return p.name .. "~" .. (t or R.Now()) end

function R.Share(kind, p)
    push(kind .. ";" .. row(p, kind == "D" and p.dnc or p.t), "GUILD")
end

-- Everything this account has contacted lately, several names to a message.
function R.SendAll(target)
    local g = R.G()
    if not g then return end
    local since, lists = R.Now() - KEEP, { C = {}, D = {} }
    for _, p in pairs(g.people) do
        if p.mine then
            if p.dnc then table.insert(lists.D, p)
            elseif p.t and p.t > since then table.insert(lists.C, p) end
        end
    end
    for _, kind in ipairs({ "D", "C" }) do
        local list, line = lists[kind], kind
        table.sort(list, function(a, b) return (a.t or 0) > (b.t or 0) end)
        for i = 1, math.min(#list, MAX_ROWS) do
            local item = ";" .. row(list[i], kind == "D" and list[i].dnc or list[i].t)
            if #line + #item > 250 then push(line, "WHISPER", target); line = kind end
            line = line .. item
        end
        if line ~= kind then push(line, "WHISPER", target) end
    end
end

local function trusted(chan, sender)
    if chan == "GUILD" then return true end
    return chan == "WHISPER" and C_GuildInfo and C_GuildInfo.MemberExistsByName and C_GuildInfo.MemberExistsByName(sender) and true or false
end

function R.OnShare(prefix, text, chan, sender)
    if prefix ~= PREFIX or not R.Safe(text) or not R.Safe(sender) then return end
    if R.Key(sender) == R.Key(R.Me()) or not trusted(chan, sender) then return end
    local g = R.G()
    if not g then return end
    local kind, rest = text:match("^(%a);?(.*)$")
    local now = R.Now()
    if kind == "Q" or kind == "q" then
        local key = R.Key(sender)
        if answered[key] and now - answered[key] < ANSWER_GAP then return end
        answered[key] = now
        R.SendAll(sender)
        if kind == "Q" then push("q", "WHISPER", sender) end      -- and ask for theirs
        return
    end
    if kind ~= "C" and kind ~= "D" and kind ~= "X" then return end
    for name, t in rest:gmatch("([^;~]+)~(%d+)") do
        t = math.min(tonumber(t) or now, now)
        local key = R.Key(name)
        local p = g.people[key]
        if #name <= 60 then
            if kind == "X" then
                -- Their whisper never arrived, so this player is free to contact again.
                if p and not p.mine and not p.dnc and p.by and R.Key(p.by) == R.Key(sender) then g.people[key] = nil end
            else
                if not p then
                    p = { name = R.Short(name), t = t, by = R.Short(sender) }
                    g.people[key] = p
                end
                p.t = p.t or t
                if kind == "D" and not p.dnc then p.dnc, p.hide = t, true end
            end
        end
    end
    R.Refresh()
end

function R.StartSharing()
    if not C_ChatInfo or not C_ChatInfo.RegisterAddonMessagePrefix then return end
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    -- The guild name isn't known in the first moments after logging in.
    C_Timer.After(12, function()
        if R.G() then push("Q", "GUILD") end
        R.Refresh()
    end)
end
