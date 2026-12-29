# Guild Recruiter

A World of Warcraft: Forever addon that makes guild recruiting simple. It adds one **Guild Recruiter** tab to the side of the Guild & Communities window, with five pages:

- **Find players**: search for online players without a guild by level, class and zone, then whisper the ones you like with one click. You can also post your recruitment message to a chat channel.
- **Replies**: everyone who answered, with buttons to invite them and welcome them in guild chat.
- **Messages**: write up to three whispers, a channel post and a welcome message. `{first}`, `{name}` and `{guild}` are filled in for you.
- **Results**: whispers, replies, invites and joins for each recruiting wave, and which whisper works best.
- **Never contact**: everyone nobody should message, who added them and when, with **Whisper** and **Allow again** buttons. It only stops recruiting messages: it never ignores anyone, and you can still whisper them yourself.

## Who can use it

The guild master, officers, and any rank with "Officer" or "Recruiter" in its name. Officer ranks with other names count too, if they can read and write officer chat. For everyone else the page is locked, and anything their addon sends is ignored.

## No spam

- Every search, whisper, channel post, invite and welcome is one click by you. No chat messages are sent automatically.
- Nobody is whispered twice, by you or by another recruiter using the addon, and you can mark people as **Never contact**.
- Channel posts are limited to one every 5 minutes per channel.

## Good to know

- **Sharing with other recruiters:** recruiters' addons automatically share who has been contacted, who must never be contacted and who was allowed again. Each recruiter keeps a full copy and passes on what others missed, so you don't all need to be online together. This uses hidden addon messages and covers only player names, times and who did it. Replies and your message texts are not shared.
- **Two recruiters, one player:** when other recruiters are around, a whisper waits one second to check nobody else just clicked the same player.
- **Never online together?** Set up Connect, below.
- Everyone recruiting should use the same version. 1.0 doesn't understand **Allow again**.
- **Invites:** if the game stops addons sending guild invites directly, the addon puts `/ginvite <name>` in your chat box and you press Enter.
- The game returns about 50 players per search. When there are more, keep clicking **Search more**.
- If you have Banner Call enabled, the people it already contacted are carried over.

## Install

1. Download the zip from [Releases](https://github.com/Kaeldrom/GuildRecruiter/releases) and extract it.
2. Put the folder in `World of Warcraft\_forever_\Interface\AddOns\` so you have `AddOns\GuildRecruiter\GuildRecruiter.toc`.

## Connect: sharing without being online together

Addons can't use the internet, so this optional helper does it for them. It lives in the addon's `Connect` folder, needs only Windows, and is set up with one double-click and a personal code. **[Connect/Guide.html](Connect/Guide.html)** explains it step by step: download it and open it in your browser.

- It reads only the lines Guild Recruiter and Guild Chronicle save for it, exchanges them with your guild's private server, and writes what's new to `AddOns\GuildSync_Data`. It never touches the game itself.
- Shared: names, times and who did it. Never shared: whispers, replies and your message texts.
- The code is the only way in, and each one can be cancelled. This version works with one guild server, so a code is needed from the person who runs it.
- The CurseForge version leaves Connect out, because helper files aren't allowed there.

## Commands

| Command | What it does |
|---|---|
| `/recruit` | Open Guild Recruiter |
| `/recruit allow <name>` | Forget someone for every recruiter, so they can be messaged again |

Works well alongside [Guild Chronicle](https://github.com/Kaeldrom/GuildChronicle), which adds its own tab next to this one.

## Tests

`pip install lupa`, then run `python tests/test_guildrecruiter.py`.
