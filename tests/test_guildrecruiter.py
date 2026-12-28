"""Runs Guild Recruiter (beside Guild Chronicle) against a mock WoW API in real Lua 5.1.
pip install lupa  then:  python tests/test_guildrecruiter.py"""
import os, re, sys
from lupa import lua51 as L

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CHRON = os.path.join(os.path.dirname(ROOT), "GuildChronicle")
rd = lambda p: open(p, encoding="utf-8").read()
MOCK = re.search(r"MOCK = r'''(.*?)'''", rd(os.path.join(CHRON, "tests", "test_guildchronicle.py")), re.S).group(1)
EXTRA = r'''
function UnitNameUnmodified() return "Testy", "Tester" end
ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
ERR_ALREADY_IN_GUILD_S = "%s is already in a guild."
function GetBuildInfo() return "1.60.1", "71542" end
function CanGuildInvite() return true end
WHO, WHOTOTAL, QUERIES, INVITED, ADDONMSG, CHAT = {}, nil, {}, {}, {}, {}
C_FriendList = {
  SendWho = function(q) QUERIES[#QUERIES+1] = q end, SetWhoToUi = function(v) WHOUI = v end,
  GetNumWhoResults = function() return #WHO, WHOTOTAL or #WHO end, GetWhoInfo = function(i) return WHO[i] end,
  IsFriend = function(g) return g == "FRIEND" end }
function who(n, lvl, class, zone, guild) return { fullName = n, level = lvl, classStr = class, filename = class:upper(), area = zone, fullGuildName = guild or "" } end
C_GuildInfo.Invite = function(n) INVITED[#INVITED+1] = n end
C_GuildInfo.MemberExistsByName = function(n) return n == "Ann Officer" end
C_ChatInfo = { SendChatMessage = function(m, k, _, t) SENT[#SENT+1] = k .. ":" .. tostring(t) .. ":" .. m end,
  InChatMessagingLockdown = function() return LOCKED == true end, RegisterAddonMessagePrefix = function() end,
  SendAddonMessage = function(p, m, c, t) ADDONMSG[#ADDONMSG+1] = c .. ":" .. tostring(t) .. ":" .. m; return RESULT or 0 end }
function GetChannelList() return 1, "General - Orgrimmar", false, 2, "Trade - City", false, 4, "World", false end
ChatFrameUtil = { OpenChat = function(t) CHAT[#CHAT+1] = t end, SendTell = function(n) CHAT[#CHAT+1] = "/w " .. n end }
BannerCallDB = { scopes = { ["18:x:horde21:thunder hooves"] = { message = "Hey {name}! {guild} wants you.",
   contacts = { ["old pal"] = { name = "Old Pal", at = NOW - 5*86400, owner = "Testy Tester", dnc = false }, ["no thanks"] = { at = 0, dnc = true } } },
  ["18:x:horde21:other guild"] = { message = "nope", contacts = { ["else where"] = { at = 5 } } } } }
'''
passed = failed = 0
def check(name, cond, got=None):
    global passed, failed
    if cond: passed += 1; print("ok  ", name)
    else: failed += 1; print("FAIL:", name, "" if got is None else repr(got))
def eq(name, a, b): check(name, a == b, a)

lua = L.LuaRuntime(unpack_returned_tuples=True)
lua.execute(MOCK); lua.execute(EXTRA)
for fn in ("GuildTabs.lua", "Core.lua", "Stats.lua", "Window.lua"): lua.execute(rd(os.path.join(CHRON, fn)))
for fn in ("GuildTabs.lua", "Core.lua", "Share.lua", "Window.lua"): lua.execute(rd(os.path.join(ROOT, fn)))
G = lua.globals()
def ev(s):
    try: return lua.eval(s)
    except L.LuaSyntaxError: return lua.execute(s)
def fire(event, *a):
    f = G.GuildRecruiter.events; f.scripts["OnEvent"](f, event, *a)
def whisper(name, msg, guid="G"):
    fire("CHAT_MSG_WHISPER", msg, name, "", "", "", "", 0, 0, "", 0, 0, guid, 0)
def found(): return ev("(function() local t = {} for _, f in ipairs((GuildRecruiter.Candidates())) do t[#t+1] = f.name end return table.concat(t, ',') end)()")
def send(name): return ev("GuildRecruiter.Whisper(GuildRecruiter.found['%s'])" % name.lower())
P = "GuildRecruiter.G().people['%s']."
wave = lambda f: ev("(function() local w = GuildRecruiter.G().waves; return #w > 0 and w[#w].%s or 0 end)()" % f)

check("shared tab file is the same in both addons", rd(os.path.join(ROOT, "GuildTabs.lua")) == rd(os.path.join(CHRON, "GuildTabs.lua")))
fire("PLAYER_LOGIN")
ev("GuildRecruiter.G()")

# ---------- import
eq("banner call contacts imported", ev("GuildRecruiter.G().imported"), 2)
check("other guild's contacts ignored", ev("GuildRecruiter.G().people['else where'] == nil"))
check("do not contact kept", ev(P % "no thanks" + "dnc ~= nil"))
eq("message carried over", ev("GuildRecruiter.G().text.whispers[1]"), "Hey {name}! {guild} wants you.")
ev("GuildRecruiter.imported = nil; GuildRecruiter.G()")
eq("importing again adds nothing", ev("GuildRecruiter.G().imported"), 2)

# ---------- searching
eq("own full name", ev("GuildRecruiter.Me()"), "Testy Tester")
eq("query", ev("GuildRecruiter.Query({min=20,max=40,class='Warlock',zone='The Barrens'})"), '20-40 c-"Warlock" z-"The Barrens"')
ev("GuildRecruiter.Search()")
eq("default search", ev("QUERIES[1]"), "10-60")
check("results come to the addon", ev("WHOUI == true"))
ev("WHO = { who('Zed Stone', 30, 'Mage', 'Ashenvale'), who('Amy Lake', 22, 'Warrior', 'The Barrens'), who('Old Pal', 40, 'Rogue', 'Durotar'), who('No Thanks', 41, 'Rogue', 'Durotar'), who('Has Guild', 33, 'Rogue', 'Durotar', 'Rivals'), who('Testy Tester', 50, 'Mage', 'Org') }")
fire("WHO_LIST_UPDATE")
eq("only new unguilded players, highest level first", found(), "Zed Stone,Amy Lake")
eq("already contacted are counted", ev("select(2, GuildRecruiter.Candidates())"), 2)
check("who results handed back to the game", ev("WHOUI == false"))
check("search paced", ev("GuildRecruiter.Search()") is False and ev("#QUERIES") == 1)
fire("WHO_LIST_UPDATE")
check("someone else's /who is ignored", ev("GuildRecruiter.pending == nil"))
ev("NOW = NOW + 6; WHOTOTAL = 120; GuildRecruiter.Search()"); fire("WHO_LIST_UPDATE")
eq("full results split the level range", ev("#GuildRecruiter.queue"), 2)
ev("NOW = NOW + 6; WHOTOTAL = nil; GuildRecruiter.Search()")
eq("next click runs the narrower search", ev("QUERIES[#QUERIES]"), "10-35")
fire("WHO_LIST_UPDATE")
eq("single level splits by class", ev("#GuildRecruiter.Split({min=10,max=10,class='',zone=''})"), 9)

# ---------- whispering
check("whisper sends", send("Zed Stone") is True)
eq("whisper text", ev("SENT[1]"), "WHISPER:Zed Stone:Hey Zed Stone! Thunder Hooves wants you.")
check("same row can't send twice", send("Zed Stone") is False and ev("#SENT") == 1)
eq("row stays in place after sending", found(), "Zed Stone,Amy Lake")
eq("wave counts it", wave("sent"), 1)
ev("NOW = NOW + 400*86400; GuildRecruiter.found['zed stone'] = {name='Zed Stone', lvl=30, className='Mage', zone='', seen=NOW}")
check("never whispered twice, even a year later", send("Zed Stone") is False and ev("#SENT") == 1)
check("and not offered again", "Zed" not in found())
ev("NOW = NOW - 400*86400; LOCKED = true")
check("no sending in chat lockdown", send("Amy Lake") is False and ev("#SENT") == 1)
ev("LOCKED = false; GuildRecruiter.G().text.whispers[2] = 'Hi {first}'")
check("second message", send("Amy Lake") is True)
eq("messages take turns", ev("SENT[2]"), "WHISPER:Amy Lake:Hi Amy")
fire("CHAT_MSG_SYSTEM", "No player named 'Amy Lake' is currently playing.")
check("offline whisper taken back", wave("sent") == 1 and wave("failed") == 1 and ev("GuildRecruiter.G().people['amy lake'] == nil"))
check("offline player can be retried", ev("GuildRecruiter.found['amy lake'].failed == true") and send("Amy Lake") is True)
eq("too long is refused", ev("(GuildRecruiter.Encode(string.rep('x', 256)))"), None)
eq("pipes doubled", ev("(GuildRecruiter.Encode('a|b'))"), "a||b")

# ---------- replies, invites, joins
whisper("Zed Stone", "sure, inv me")
eq("reply tracked", ev(P % "zed stone" + "reply"), "sure, inv me")
whisper("Zed Stone", "hello?")
eq("one reply per person", wave("replies"), 1)
whisper("Random Guy", "wts sword")
check("unrelated whisper ignored", ev("GuildRecruiter.G().people['random guy'] == nil"))
eq("waiting", ev("select(2, GuildRecruiter.Replies())"), 1)
ev("GuildRecruiter.Invite(" + P[:-1] % "zed stone" + ")")
check("one-click invite", ev("INVITED[1]") == "Zed Stone" and ev("#CHAT") == 0)
fire("ADDON_ACTION_FORBIDDEN", "SomethingElse", "x")
eq("other addons' blocks ignored", ev("#CHAT"), 0)
fire("ADDON_ACTION_FORBIDDEN", "GuildRecruiter", "Invite")
eq("blocked invite falls back to the chat box", ev("CHAT[1]"), "/ginvite Zed Stone")
ev("GuildRecruiter.Invite(" + P[:-1] % "zed stone" + ")")
check("remembers the block", ev("#INVITED") == 1 and ev("#CHAT") == 2)
fire("CHAT_MSG_SYSTEM", "You have invited Zed Stone to join your guild.")
check("invite confirmed", wave("invites") == 1 and ev("select(2, GuildRecruiter.Replies())") == 0)
fire("CHAT_MSG_SYSTEM", "Zed Stone has joined the guild.")
fire("CHAT_MSG_SYSTEM", "Zed Stone has joined the guild.")
eq("join credited once", wave("joins"), 1)
ev("GuildRecruiter.Welcome(" + P[:-1] % "zed stone" + ")")
eq("welcome", ev("SENT[#SENT]"), "GUILD:nil:Welcome to Thunder Hooves, Zed!")
whisper("Amy Lake", "no thanks"); ev("GuildRecruiter.DoNotContact(" + P[:-1] % "amy lake" + ")")
eq("never contact hides them", ev("#(GuildRecruiter.Replies())"), 0)
check("allow lifts it", ev("GuildRecruiter.Allow('Amy Lake')") is True)

# ---------- channel posts
eq("world channel picked by default", ev("GuildRecruiter.Channel(GuildRecruiter.G()).key"), "World")
check("post", ev("GuildRecruiter.Post()") is True and ev("SENT[#SENT]").startswith("CHANNEL:4:<Thunder Hooves>"))
check("post held for 5 minutes", ev("GuildRecruiter.Post()") is False)
whisper("Post Reader", "inv please")
check("whisper after a post is a reply", ev(P % "post reader" + "src") == "post" and wave("replies") == 3, wave("replies"))
whisper("My Friend", "hey", "FRIEND")
check("friends aren't recruits", ev("GuildRecruiter.G().people['my friend'] == nil"))
ev("NOW = NOW + 31*60"); whisper("Late Person", "hi")
check("late whisper ignored", ev("GuildRecruiter.G().people['late person'] == nil"))
ev("GuildRecruiter.EndWave(GuildRecruiter.G()); GuildRecruiter.Post()")
eq("new wave", ev("#GuildRecruiter.G().waves"), 2)
ev("NOW = NOW + 3*3600; GuildRecruiter.Post()")
eq("a long break starts another", ev("#GuildRecruiter.G().waves"), 3)
s = ev("GuildRecruiter.Results(GuildRecruiter.G(), 'all')")
check("results add up", s.joins == 1 and s.posts == 3 and s.replies == 3 and s.msgs[1].joins == 1)

# ---------- sharing
ev("for i = 1, 60 do run_timers() end")
check("own contacts are announced to the guild", "GUILD:nil:C;Zed Stone~" in (ev("ADDONMSG[1]") or ev("ADDONMSG[2]")) or any("C;Zed Stone~" in ev("ADDONMSG[%d]" % i) for i in range(1, ev("#ADDONMSG") + 1)))
ev("ADDONMSG = {}")
share = lambda text, chan, who: fire("CHAT_MSG_ADDON", "GuildRecruit1", text, chan, who, "", 0, 0, "", 0)
share("C;Shared One~1799990000;Shared Two~1799990001", "GUILD", "Ann Officer")
check("officer's contacts blocked here", ev(P % "shared one" + "by") == "Ann Officer" and ev(P % "shared two" + "t") == 1799990001)
ev("GuildRecruiter.found['shared one'] = {name='Shared One', lvl=9, className='', zone='', seen=NOW}"); n = ev("#SENT")
check("can't whisper someone an officer did", send("Shared One") is False and ev("#SENT") == n)
share("X;Shared One~1", "GUILD", "Ann Officer")
check("officer's failed whisper frees them", ev("GuildRecruiter.G().people['shared one'] == nil"))
share("X;Old Pal~1", "GUILD", "Ann Officer")
check("but not our own contacts", ev("GuildRecruiter.G().people['old pal'] ~= nil"))
share("D;Shared Two~1799990002", "GUILD", "Ann Officer")
check("never contact is shared", ev(P % "shared two" + "dnc ~= nil"))
share("C;Evil Row~1", "WHISPER", "Stranger Danger")
check("strangers can't add names", ev("GuildRecruiter.G().people['evil row'] == nil"))
share("C;Self Row~1", "GUILD", "Testy Tester")
check("own echo ignored", ev("GuildRecruiter.G().people['self row'] == nil"))
ev("for i = 1, 40 do GuildRecruiter.G().people['bulk p'..i] = {name='Bulk P'..i, t=NOW-i, mine=true} end")
share("Q", "GUILD", "Ann Officer")
ev("for i = 1, 40 do run_timers() end")
msgs = [ev("ADDONMSG[%d]" % i) for i in range(1, ev("#ADDONMSG") + 1)]
body = [m.split(":", 2)[2] for m in msgs]
check("catch-up goes to the asker only", bool(msgs) and all(m.startswith("WHISPER:Ann Officer:") for m in msgs), msgs[:3])
check("catch-up fits the size limit", max(map(len, body)) <= 255)
check("catch-up is complete", sum(b.count("Bulk P") for b in body) == 40 and "Shared Two" not in "".join(body))
eq("and asks for theirs", body[-1], "q")
share("Q", "GUILD", "Ann Officer"); ev("run_timers()")
eq("not repeated straight away", ev("#ADDONMSG"), len(msgs))

# ---------- window, next to Guild Chronicle
ev("NewCommunitiesFrame()"); G.GuildTabs.watcher.scripts.OnEvent(None, "ADDON_LOADED", "Blizzard_Communities")
check("our tab sits below Guild Chronicle's", ev("rawequal(GuildRecruiter.page.sideTab.points[1][2], GuildChronicle.UI.page.sideTab) and rawequal(GuildChronicle.UI.page.sideTab.points[1][2], CommunitiesFrame.GuildInfoTab)"))
ev("SlashCmdList.GUILDRECRUITER('')")
check("/recruit opens it", ev("GuildRecruiterFrame:IsShown() and GuildRecruiter.UI.findList ~= nil"))
ev("GuildChronicle.UI.page.sideTab:Click()")
check("switching to Guild Chronicle closes it", ev("GuildChronicleFrame:IsShown() and not GuildRecruiterFrame:IsShown() and not GuildRecruiter.page.sideTab:GetChecked()"))
ev("GuildRecruiter.page.sideTab:Click()")
check("and back", ev("not GuildChronicleFrame:IsShown() and GuildRecruiterFrame:IsShown() and GuildRecruiter.page.sideTab:GetChecked()"))
check("chat bar still lowered", ev("CommunitiesFrame.Chat.ScrollBar.strata") == "MEDIUM")
for t in ("find", "replies", "messages", "results"):
    ev("GuildRecruiter.page:ShowTab('%s')" % t)
    check("tab %s renders" % t, ev("GuildRecruiter.page.pages.%s:IsShown()" % t))
eq("replies tab shows the count", ev("GuildRecruiter.page.tabs.replies:GetText()"), "Replies (1)")
eq("side tab badge", ev("GuildRecruiter.page.sideTab.count:GetText()"), "1")
ev("GuildRecruiter.page:ShowTab('find'); GuildRecruiter.UI.minBox:SetText('40'); GuildRecruiter.UI.maxBox:SetText('20'); GuildRecruiter.UI.zoneBox:SetText(' Dur\"otar '); NOW = NOW + 60; GuildRecruiter.UI.searchButton:Click()")
eq("filters applied on search", ev("QUERIES[#QUERIES]"), '20-40 z-"Durotar"')
fire("WHO_LIST_UPDATE")
ev("local e = GuildRecruiter.UI.boxes[4].edit; e:SetText('Join\\nus'); e.scripts.OnTextChanged(e, true)")
eq("typing saves the message", ev("GuildRecruiter.G().text.post"), "Join us")
n = ev("#SENT"); ev("for i = 1, 20 do run_timers() end; NOW = NOW + 9999; GuildRecruiter.Refresh()")
eq("nothing is ever sent without a click", ev("#SENT"), n)
ev("CommunitiesFrame.ChatTab:Click()")
check("Blizzard tab closes it", ev("not GuildRecruiterFrame:IsShown() and CommunitiesFrame.Chat.ScrollBar.strata == 'HIGH'"))

print("\n%d passed, %d failed" % (passed, failed))
sys.exit(1 if failed else 0)
