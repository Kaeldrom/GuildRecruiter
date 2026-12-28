# Guild Recruiter

A World of Warcraft: Forever addon that makes guild recruiting simple. It adds one **Guild Recruiter** tab to the side of the Guild & Communities window, with four pages:

- **Find players**: search for online players without a guild by level, class and zone, then whisper the ones you like with one click. You can also post your recruitment message to a chat channel.
- **Replies**: everyone who answered, with buttons to invite them and welcome them in guild chat.
- **Messages**: write up to three whispers, a channel post and a welcome message. `{first}`, `{name}` and `{guild}` are filled in for you.
- **Results**: whispers, replies, invites and joins for each recruiting wave, and which whisper works best.

## No spam

- Every search, whisper, channel post, invite and welcome is one click by you. No chat messages are sent automatically.
- Nobody is whispered twice, and you can mark people as **Never contact**.
- Channel posts are limited to one every 5 minutes per channel.

## Good to know

- **Sharing with other recruiters:** guild members who also use the addon automatically share who has been contacted, so two of you don't whisper the same person. This uses hidden addon messages and covers only names, times and "never contact" marks. Replies and your message texts are not shared.
- **Invites:** if the game stops addons sending guild invites directly, the addon puts `/ginvite <name>` in your chat box and you press Enter.
- The game returns about 50 players per search. When there are more, keep clicking **Search more**.
- If you have Banner Call enabled, the people it already contacted are carried over.

## Install

1. Download the zip from [Releases](https://github.com/Kaeldrom/GuildRecruiter/releases) and extract it.
2. Put the folder in `World of Warcraft\_forever_\Interface\AddOns\` so you have `AddOns\GuildRecruiter\GuildRecruiter.toc`.

## Commands

| Command | What it does |
|---|---|
| `/recruit` | Open Guild Recruiter |
| `/recruit allow <name>` | Forget someone, so they can be messaged again |

Works well alongside [Guild Chronicle](https://github.com/Kaeldrom/GuildChronicle), which adds its own tab next to this one.

## Tests

`pip install lupa`, then run `python tests/test_guildrecruiter.py`.
