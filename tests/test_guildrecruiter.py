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
RANK, RANKINDEX = "Officer", 1
function GetGuildInfo() return "Thunder Hooves", RANK, RANKINDEX end
FLAGS = {}
C_GuildInfo.GuildControlGetRankFlags = function(i) return FLAGS[i] or {} end
ROSTER = { { name = "Ann Officer", rank = "Officer", ri = 1 }, { name = "Moe Member", rank = "Member", ri = 5 } }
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
for fn in re.findall(r"^\S+\.lua", rd(os.path.join(CHRON, "GuildChronicle.toc")), re.M): lua.execute(rd(os.path.join(CHRON, fn)))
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
qs = lambda q: ev("(function() local t = {} for _, s in ipairs(GuildRecruiter.Split(%s)) do t[#t+1] = GuildRecruiter.Query(s) end return table.concat(t, '|') end)()" % q)
one = qs("{min=10,max=10,class='',zone='Durotar'}")
check("single level splits by race, never by class", one.count("|") >= 3 and 'r-"' in one and "c-" not in one and one.count('z-"Durotar"') == one.count("|") + 1, one)
ev("GuildRecruiter.races['Blood Elf'] = true")
check("races seen in results are searched too", 'r-"Blood Elf"' in qs("{min=10,max=10}"))
ev("GuildRecruiter.races = {}")
eq("full race splits by name", qs("{min=10,max=10,race='Orc'}").split("|")[0], '10-10 r-"Orc" n-"a"')
eq("splitting ends", qs("{min=10,max=10,race='Orc',name='a'}"), "")

# ---------- whispering
check("whisper sends", send("Zed Stone") is True)
eq("whisper text", ev("SENT[1]"), "WHISPER:Zed Stone:Hey Zed Stone! Thunder Hooves wants you.")
check("same row can't send twice", send("Zed Stone") is False and ev("#SENT") == 1)
eq("row stays in place after sending", found(), "Zed Stone,Amy Lake")
ev("GuildRecruiter.Settle()")
eq("next search puts whisper buttons on top", found(), "Amy Lake,Zed Stone")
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
def sent_msgs(): return [ev("ADDONMSG[%d]" % i) for i in range(1, ev("#ADDONMSG") + 1)]
check("own contacts are announced to the guild", any(m.startswith("GUILD:nil:C;Zed Stone~") for m in sent_msgs()))
check("says hello once", sum(m == "GUILD:nil:Q;2" for m in sent_msgs()) == 1, sent_msgs())
ev("ADDONMSG = {}")
share = lambda text, chan, who: fire("CHAT_MSG_ADDON", "GuildRecruit1", text, chan, who, "", 0, 0, "", 0)
share("C;Shared One~1799990000;Shared Two~1799990001", "GUILD", "Ann Officer")
check("1.0 officer's contacts blocked here", ev(P % "shared one" + "by") == "Ann Officer" and ev(P % "shared two" + "t") == 1799990001)
share("C;Relayed One~1799990000~Bob Recruiter;Relayed Two~1799990000~Cat", "GUILD", "Ann Officer")
check("passed-on contacts keep who did it", ev(P % "relayed one" + "by") == "Bob Recruiter" and ev(P % "relayed two" + "by") == "Cat")
ev("GuildRecruiter.found['shared one'] = {name='Shared One', lvl=9, className='', zone='', seen=NOW}"); n = ev("#SENT")
check("can't whisper someone an officer did", send("Shared One") is False and ev("#SENT") == n)
share("X;Shared One~1799990000", "GUILD", "Ann Officer")
check("officer's failed whisper frees them", ev("GuildRecruiter.G().people['shared one'] == nil"))
share("C;Shared One~1799990000~Ann Officer", "GUILD", "Ann Officer")
check("and a late copy doesn't bring it back", ev("GuildRecruiter.G().people['shared one'] == nil"))
share("X;Old Pal~1", "GUILD", "Ann Officer")
check("but not our own contacts", ev("GuildRecruiter.G().people['old pal'] ~= nil"))
share("D;Shared Two~1799990002", "GUILD", "Ann Officer")
check("never contact is shared", ev(P % "shared two" + "dnc ~= nil"))
for who, chan in (("Stranger Danger", "WHISPER"), ("Moe Member", "GUILD"), ("Moe Member", "WHISPER")):
    share("D;Evil Row~1", chan, who)
    check("%s can't add names by %s" % (who, chan), ev("GuildRecruiter.G().people['evil row'] == nil"))
share("C;Self Row~1", "GUILD", "Testy Tester")
check("own echo ignored", ev("GuildRecruiter.G().people['self row'] == nil"))
ev("for i = 1, 40 do GuildRecruiter.G().people['bulk p'..i] = {name='Bulk P'..i, t=NOW-i-100*86400, mine=true} end; ADDONMSG = {}")
share("Q", "GUILD", "Ann Officer")
ev("for i = 1, 40 do run_timers() end")
msgs = sent_msgs()
body = [m.split(":", 2)[2] for m in msgs]
check("catch-up goes to the asker only", bool(msgs) and all(m.startswith("WHISPER:Ann Officer:") for m in msgs), msgs[:3])
check("catch-up fits the size limit", max(map(len, body)) <= 255)
check("catch-up includes old contacts", sum(b.count("Bulk P") for b in body) == 40)
eq("and asks a 1.0 copy for theirs", body[-1], "q")
share("Q", "GUILD", "Ann Officer"); ev("run_timers()")
eq("not repeated straight away", ev("#ADDONMSG"), len(msgs))

# ---------- several recruiters at once, each with their own copy of the addon
class Client:
    def __init__(self, name, rank="Officer", index=1):
        self.name, self.online, self.heard = name, False, 0
        self.lua = L.LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(MOCK); self.lua.execute(EXTRA)
        first, last = name.split()
        self.lua.execute("BannerCallDB = nil; RANK, RANKINDEX = '%s', %d; function UnitNameUnmodified() return '%s', '%s' end" % (rank, index, first, last))
        self.ev("ROSTER = {%s}" % ",".join("{name='%s',rank='%s',ri=%d}" % m for m in MEMBERS))
        self.load()
    def load(self):
        for fn in ("GuildTabs.lua", "Core.lua", "Share.lua", "Window.lua"): self.lua.execute(rd(os.path.join(ROOT, fn)))
    def ev(self, s):
        try: return self.lua.eval(s)
        except L.LuaSyntaxError: return self.lua.execute(s)
    def fire(self, event, *a):
        f = self.lua.globals().GuildRecruiter.events; f.scripts["OnEvent"](f, event, *a)
    def login(self): self.load(); self.ev("ADDONMSG = {}"); self.heard = 0; self.online = True; self.fire("PLAYER_LOGIN")
    def logout(self): self.online = False
    def whisper(self, n):
        self.ev("GuildRecruiter.found['%s'] = {name='%s', lvl=9, className='', zone='', seen=NOW}" % (n.lower(), n))
        return self.ev("GuildRecruiter.Whisper(GuildRecruiter.found['%s'])" % n.lower())
    def block(self, n): self.ev("GuildRecruiter.DoNotContact((GuildRecruiter.Person(GuildRecruiter.G(), '%s')))" % n)
    def allow(self, n): return self.ev("GuildRecruiter.Allow('%s')" % n)
    def knows(self, n): return self.ev("GuildRecruiter.G().people['%s'] ~= nil" % n.lower())
    def blocked(self, n): return self.ev("(function() local p = GuildRecruiter.G().people['%s'] return p ~= nil and p.dnc ~= nil end)()" % n.lower())
    def sent(self, n): return self.ev("(function() local c = 0 for _, s in ipairs(SENT) do if s:find('WHISPER:%s', 1, true) then c = c + 1 end end return c end)()" % n)
MEMBERS = [("Anna One", "Officer", 1), ("Ben Two", "Recruiter", 4), ("Cat Three", "Guild Master", 0), ("Moe Member", "Member", 5)]
team = {n.split()[0]: Client(n, r, i) for n, r, i in MEMBERS}
A, B, C, M = team["Anna"], team["Ben"], team["Cat"], team["Moe"]
traffic = [0]
def deliver():
    for c in team.values():
        while c.heard < c.ev("#ADDONMSG"):
            c.heard += 1
            if not c.online: continue
            chan, target, text = c.ev("ADDONMSG[%d]" % c.heard).split(":", 2)
            traffic[0] += 1
            for o in team.values():
                if o.online and (chan == "GUILD" or o.name == target): o.fire("CHAT_MSG_ADDON", "GuildRecruit1", text, chan, c.name, "", 0, 0, "", 0)
def run(n=60):
    for _ in range(n):
        for c in team.values():
            c.ev("NOW = NOW + 1")
            if c.online: c.ev("run_timers()")
        deliver()

A.login(); run()
A.whisper("Target One"); A.block("Rude Guy"); run()
B.login(); run()
check("offline recruiter catches up", B.knows("Target One") and B.blocked("Rude Guy"))
A.logout(); run(); C.login(); run()
check("passed on by someone else", C.knows("Target One") and C.blocked("Rude Guy"))
eq("with the original name", C.ev("GuildRecruiter.G().people['rude guy'].dncBy"), "Anna One")
check("allowed again by another recruiter", C.allow("Rude Guy") and not C.knows("Rude Guy")); run()
check("reaches everyone online", not B.knows("Rude Guy"))
B.logout(); A.login(); run()
check("and the one who made the block", not A.knows("Rude Guy"))
B.login(); run()
check("the block never comes back", not any(c.knows("Rude Guy") for c in (A, B, C)))
B.block("Rude Guy"); run()
check("can be blocked anew", all(c.blocked("Rude Guy") for c in (A, B, C)))
A.logout(); run(5); A.login(); traffic[0] = 0; run()
check("a relog only sends what's new", traffic[0] <= 12, traffic[0])

A.whisper("Popular Guy"); C.whisper("Popular Guy"); deliver(); run(5)
eq("two clicks at once send one whisper", (A.sent("Popular Guy"), C.sent("Popular Guy")), (1, 0))
check("and both know about it", A.knows("Popular Guy") and C.knows("Popular Guy"))
A.whisper("Next Guy"); deliver()
check("can't click someone being whispered", C.whisper("Next Guy") is False); run(5)
eq("sent after the check", A.sent("Next Guy"), 1)
A.whisper("Gone Guy"); run(3); A.fire("CHAT_MSG_SYSTEM", "No player named 'Gone Guy' is currently playing."); run()
check("a whisper that never arrived frees them everywhere", not any(c.knows("Gone Guy") for c in (A, B, C)))
B.logout(); run(3); B.login(); run()
check("and stays that way", not any(c.knows("Gone Guy") for c in (A, B, C)))
check("tried again later", A.whisper("Gone Guy")); run(5)
check("which counts this time", A.sent("Gone Guy") == 2 and all(c.knows("Gone Guy") for c in (A, B, C)))

# ---------- the shared database: two recruiters who are never online together
def connect(*who):      # what the server and Connect do between sessions
    import re as _re
    db = connect.db
    for c in who:
        for i in range(1, (c.ev("GuildRecruiterOut and #GuildRecruiterOut or 0")) + 1):
            _, guild, app, kind, key, t, data = c.ev("GuildRecruiterOut[%d]" % i).split(";", 6)
            if int(t) > db.get((app, kind, key), (-1,))[0]: db[(app, kind, key)] = (int(t), data)
    for c in who:
        c.lua.globals().ROWS = c.lua.table_from([";".join((a, k, key, str(t), d)) for (a, k, key), (t, d) in db.items()])
        c.ev("GuildSyncData = { t = NOW, guild = 'Thunder Hooves', rows = ROWS }")
connect.db = {}
P, Q = Client("Pat Four"), Client("Quin Five"); MEMBERS += [("Pat Four", "Officer", 1), ("Quin Five", "Officer", 1)]
for c in (P, Q): c.ev("ROSTER = {%s}" % ",".join("{name='%s',rank='%s',ri=%d}" % m for m in MEMBERS))
def solo(c, act=lambda: None):
    connect(c); c.login()
    for _ in range(30): c.ev("NOW = NOW + 1; run_timers()")
    act()
    for _ in range(5): c.ev("NOW = NOW + 1; run_timers()")
    c.fire("PLAYER_LOGOUT"); c.logout(); connect(c)
    for o in (P, Q): o.ev("NOW = %d" % c.ev("NOW"))
c0 = P.ev("NOW"); Q.ev("NOW = %d" % c0)
solo(P, lambda: (P.whisper("Lone Target"), P.block("Lone Pest")))
solo(Q); check("contacts arrive without meeting", Q.knows("Lone Target") and Q.blocked("Lone Pest"))
eq("with who did it", Q.ev("GuildRecruiter.G().people['lone target'].by"), "Pat Four")
check("and can't be whispered twice", Q.whisper("Lone Target") is False)
eq("nothing new, nothing sent", Q.ev("#GuildRecruiterOut"), 0)
solo(Q, lambda: Q.allow("Lone Pest")); solo(P)
check("allowing again arrives too", not P.knows("Lone Pest")); solo(Q); check("and stays", not Q.knows("Lone Pest"))
solo(P, lambda: P.block("Lone Pest")); solo(Q); check("a newer block wins", Q.blocked("Lone Pest"))
solo(P, lambda: (P.whisper("Ghost Guy"), P.ev("run_timers()"), P.fire("CHAT_MSG_SYSTEM", "No player named 'Ghost Guy' is currently playing."))); solo(Q)
check("undelivered whispers don't count", not Q.knows("Ghost Guy"))
check("status line", Q.ev("GuildRecruiter.CloudTime()") is not None)
X = Client("Moe Member", "Member", 5); connect(X); X.login(); X.ev("for i = 1, 30 do run_timers() end"); X.fire("PLAYER_LOGOUT")
check("members neither read nor write it", not X.knows("Lone Target") and X.ev("GuildRecruiterOut") is None)
st = lambda: Q.ev("(GuildRecruiter.CloudState())")
eq = lambda n, a, b: check(n, a == b)
eq("fresh list is ok", st(), "ok"); check("ok: whispers aren't held", Q.ev("GuildRecruiter.CloudHold()") is None)
Q.ev("OLDT = GuildSyncData.t; GuildSyncData.t = GuildSyncData.t - 40 * 60"); eq("not fresh when the game read it: down", st(), "down")
check("first whisper held, second goes", "Not sent" in Q.ev("GuildRecruiter.CloudHold()") and Q.ev("GuildRecruiter.CloudHold()") is None)
Q.ev("GuildSyncData.t = OLDT; NOW = NOW + 5 * 3600"); eq("a long session only suggests a reload", (st(), Q.ev("GuildRecruiter.CloudWarning()")), ("old", None)); Q.ev("NOW = NOW - 5 * 3600")
Q.ev("OLDG = GuildSyncData; GuildSyncData = nil"); eq("Connect gone after being used: off", st(), "off")
Q.ev("SlashCmdList.GUILDRECRUITER('noconnect')"); eq("unless you say so", st(), None); Q.ev("GuildSyncData = OLDG")
Q.ev("GuildSyncData = nil"); Q.fire("PLAYER_LOGOUT"); check("no Connect, nothing saved", Q.ev("GuildRecruiterOut") is None)

# ---------- ranks
M.login(); run()
check("members get nothing", not M.knows("Target One") and M.ev("#ADDONMSG") == 0)
check("members can't whisper, post or search", M.whisper("Some One") is False and M.ev("GuildRecruiter.Post()") is False and M.ev("GuildRecruiter.Search()") is False and M.ev("#SENT") == 0)
M.ev("GuildRecruiter.CanUse = function() return true end; GuildRecruiter.Share('D', 'Victim Guy', NOW)"); deliver()
check("a tampered copy is still ignored", M.ev("#ADDONMSG") == 1 and not any(c.knows("Victim Guy") for c in (A, B, C)))
can = lambda rank, i: ev("GuildRecruiter.RankAllowed('%s', %d)" % (rank, i))
check("allowed ranks", all(can(*r) for r in (("Warchief", 0), ("Officer", 1), ("Officer Alt", 2), ("Head Recruiter", 4))))
check("other ranks", not any(can(*r) for r in (("Member", 5), ("Recruit", 6), ("Veteran", 4))))
ev("FLAGS[4] = { true, true, true, true }")
check("a renamed officer rank counts", can("Warlord", 3) is True)

# ---------- window, next to Guild Chronicle
ev("NewCommunitiesFrame()"); G.GuildTabs.watcher.scripts.OnEvent(None, "ADDON_LOADED", "Blizzard_Communities")
check("our tab sits below Blizzard's, Guild Chronicle's above them", ev("rawequal(GuildRecruiter.page.sideTab.points[1][2], CommunitiesFrame.GuildInfoTab) and rawequal(CommunitiesFrame.ChatTab.points[1][2], GuildChronicle.UI.page.sideTab)"))
ev("SlashCmdList.GUILDRECRUITER('')")
check("/recruit opens it", ev("GuildRecruiterFrame:IsShown() and GuildRecruiter.UI.findList ~= nil"))
ev("GuildChronicle.UI.page.sideTab:Click()")
check("switching to Guild Chronicle closes it", ev("GuildChronicleFrame:IsShown() and not GuildRecruiterFrame:IsShown() and not GuildRecruiter.page.sideTab:GetChecked()"))
ev("GuildRecruiter.page.sideTab:Click()")
check("and back", ev("not GuildChronicleFrame:IsShown() and GuildRecruiterFrame:IsShown() and GuildRecruiter.page.sideTab:GetChecked()"))
check("chat bar still lowered", ev("CommunitiesFrame.Chat.ScrollBar.strata") == "MEDIUM")
for t in ("find", "replies", "messages", "results", "blocked"):
    ev("GuildRecruiter.page:ShowTab('%s')" % t)
    check("tab %s renders" % t, ev("GuildRecruiter.page.pages.%s:IsShown()" % t))
ev("GuildRecruiter.DoNotContact((GuildRecruiter.Person(GuildRecruiter.G(), 'Listed Guy')))")
check("blocked player listed", ev("GuildRecruiter.UI.blockedList.rows[1].name:GetText()") == "Listed Guy" and ev("GuildRecruiter.UI.blockedList.rows[1].by:GetText()") == "Testy Tester")
ev("TOLD = nil; IGNORED = nil; ChatFrameUtil = ChatFrameUtil or {}; ChatFrameUtil.SendTell = function(n) TOLD = n end; C_FriendList.AddIgnore = function(n) IGNORED = n end"); n = ev("#SENT")
ev("GuildRecruiter.UI.blockedList.rows[1].talk:Click()")
check("can still be whispered by hand", ev("TOLD") == "Listed Guy" and ev("#SENT") == n and ev("GuildRecruiter.G().people['listed guy'].dnc") is not None)
ev("GuildRecruiter.DoNotContact((GuildRecruiter.Person(GuildRecruiter.G(), 'Listed Guy')))"); check("never put on ignore", ev("IGNORED") is None)
ev("GuildRecruiter.UI.blockedList.rows[1].allow:Click()")
check("allow again button", ev("GuildRecruiter.G().people['listed guy'] == nil"))
ev("RANK, RANKINDEX = 'Member', 5; GuildRecruiter.Refresh()")
check("page locked for members", ev("GuildRecruiter.UI.lock:IsShown()") is True)
ev("RANK, RANKINDEX = 'Officer', 1; GuildRecruiter.Refresh()")
check("and unlocked for officers", ev("GuildRecruiter.UI.lock:IsShown()") is False)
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
