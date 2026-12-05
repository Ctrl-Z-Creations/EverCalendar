# EverCalendar (Beta)

**A guild calendar for raids, dungeons, PvP and social nights. Weekly schedules, role-based signups, an automatic roster with a bench, and full two-way sync with the in-game calendar, so members without the addon can still sign up. Built for WoW Forever.**

![EverCalendar](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/EVC_Slide_1.jpg)

EverCalendar gives your guild one place to plan raids, dungeons, PvP nights and social events. Officers set up the schedule once. Members see what's coming, pick their roles, and answer with one click. The addon fills the roster for you: tanks, healers and DPS in their slots, and everyone else on the bench.

Everything syncs between guildmates who have the addon. For everyone else, EverCalendar posts your events to the game's own guild calendar and reads the signups back, so nobody gets left out.

Type **/evc**, or click the minimap button, to open it.

> **🧪 EverCalendar is in beta.** It works, but it's still being tested with real guilds, so you may run into bugs or rough edges. If you're willing to help test it, I'd love to hear how it goes: what worked, what broke, and what you'd change. Leave a comment here on the addon page, or open an issue on GitHub at **https://github.com/Ctrl-Z-Creations/EverCalendar/issues**. Thank you for helping make it better!

---

![For Members](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/1_For_Members.png)

![Upcoming](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/EVC_Upcoming.png)

- **See what's coming.** The Upcoming tab lists the next few weeks, grouped by week, with your next three events up top as cards. The Calendar tab shows the whole month.
- **Answer in one click.** Accept, Tentative or Decline, right from the list or the event page. You can change your answer any time.
- **Pick your roles in order.** Tank, healer and DPS, in the order you'd like to play them. If the raid is full of healers, the roster can put you in your second choice instead of the bench. Your roles are remembered for next time.
- **Know where you stand.** Each event page shows the full roster by role, the bench, who's tentative and who can't make it. If an officer moves you (into the raid, to the bench, to a different role), you'll get a message.
- **See what changed.** A blue diamond marks events that are new or have changed since you last looked: a new time, new notes, a cancelled night, or your spot in the roster. Hover the diamond to see exactly what's different. It shows on the minimap button too, so you'll know without opening the window.
- **Server time or your own.** Times are shown in server time by default, so the whole guild agrees on when an event starts. Switch to your local time from the clock menu in the top right.

![Raid event page](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/EVC_Raid.png)

![Social event page](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/EVC_Social.png)

![Calendar](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/EVC_Calendar.png)

---

![For Officers](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/2_For_Officers.png)

![Event Schedule](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/EVC_Event_Schedule.png)

- **Weekly schedules.** Set it up once ("Barrow Deeps, Mondays at 8:00") and every week's night appears on its own. Set the start time, length, raid size, role slots, leader, location and notes.
- **One-time events.** For anything that isn't weekly. Save one as a **draft** to prepare it quietly, then make it visible when you're ready.
- **Event presets.** Ready-made presets for common raids (Barrow Deeps 10, Hyjal Summit 20, Onyxia's Lair 40 and more), dungeons, battlegrounds and social events, each with sensible role slots. Edit them or make your own.
- **Four event types.**
  - **Raid**: role slots and a bench
  - **Dungeon**: signups are split into groups of 5 automatically
  - **PvP**: battleground presets with their level ranges and team sizes
  - **Social**: Guild Meeting, Fishing Event, Roleplay Event or anything else. Give a social night its own name ("Guild Photo Day"), and turn role tracking on or off.
- **The roster fills itself.** EverCalendar places signups by role and order of signup, and puts the rest on the bench. You can still pin anyone to a slot or the bench by hand, and **Reset Slots** puts it back to automatic.
- **Change one night without touching the schedule.** Move a night, change its length, leader or notes, or **Cancel** it for a holiday. Cancelling keeps everyone's signups, and **Restore** brings it back.
- **End a weekly event** when the guild moves on to the next raid. Past nights keep their signups and history. **Resume** starts it up again.
- **Invite Roster** sends group invites to everyone in the raid slots, and notices when someone is online on an alt.
- **Ranks.** Choose which guild ranks are officers, and add a **Raid Leader** rank that can run the schedule without full officer rights. The named leader of a night can manage that night's roster.
- **Edit Log.** The last 200 changes, with who made them and when.

![Dungeon groups](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/EVC_Dungeon.png)

![Event Presets](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/EVC_Event_Presets.png)

![Ranks](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/EVC_Ranks.png)

![Edit Log](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/EVC_Edit_Log.png)

---

![Syncing Events](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/3_Syncing_Events.png)

### Between guildmates with the addon
Every change syncs on its own: new events, signups, roster moves, cancelled nights and notes. There's nothing to export or share.
- **Everyone keeps a full copy.** Each guildmate with the addon holds the whole calendar and passes along anything new, so it doesn't depend on any one officer being online.
- **Catches up when you log in.** If you missed changes while you were offline, the next guildmate with the addon you're online with fills you in.
- **Changes you make offline go out later.** Edit the schedule when nobody else is on, and it reaches the guild the next time someone with the addon logs in alongside you.
- **Only the right people can change things.** Each change is checked against your guild ranks: officers manage the schedule and presets, Raid Leaders run nights, and members can only answer for themselves.

### With the in-game calendar
Not everyone in your guild will install an addon. EverCalendar works with the game's own guild calendar so they don't have to.

- **Publish** an event to the guild calendar with one click (top right of Upcoming). The title, time and notes are filled in for you.
- **Signups come back both ways.** Members who answer in the game calendar show up in EverCalendar's roster. Answers made in EverCalendar are written to the game calendar too.
- **Post to Calendar** marks the raid as Confirmed and the bench as Standby in the game calendar, so members without the addon can see whether they're in.
- **Cancelling or deleting** an event removes it from the game calendar too.

A few limits come from the game itself:
- The game only lets addons change the calendar straight from a click, one event at a time. Publishing several events means one click each.
- Publishing needs a guild rank with calendar permission.
- Game calendar signups have no roles. EverCalendar uses the player's last roles from the addon, or their class if it only has one role, and otherwise marks them with a "?" for an officer to place.
- Keep the game's calendar window closed while EverCalendar is reading or writing. If it's open, EverCalendar waits and tells you to click again.

---

![Three Designs](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/4_Three_Designs.png)

- **Tavern** (the default): a warm tavern wall with your guild's banner, colors and emblem, plus a few props around the edges. Characters without a guild get their faction's banner and colors instead.
- **Simple**: the same banner and tavern wall in a simple window, with no props or animations.
- **Classic**: a clean Blizzard-style window.

Pick one in **Settings** (the gear button in the window, or **Options → AddOns → EverCalendar**), or with `/evc skin tavern`, `simple` or `classic`. Switching needs a /reload. Settings is also where you turn animations off, switch to a 24-hour clock, resize the window or hide the minimap button.

![Simple look](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/EVC_Simple.png)

![Classic look](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/EVC_Classic.png)

---

![Demo Content](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverCalendar/main/media/5_Demo_Content.png)

**`/evc demo`** fills the window with a made-up guild, **The EverGuard**, so you can click through every screen before setting up your own. You're its Guild Master, so the officer tools are open to you too. Run `/evc demo` again to turn it off.

What's in it:
- About 30 made-up members across every class, with ranks, roles and a mix of Accepted, Tentative and Declined answers. Some signed up through the game calendar.
- Weekly raids (Barrow Deeps twice a week, Hyjal Summit, Onyxia's Lair), plus a dungeon night, World PvP, a Guild Meeting, a Fishing Event and a Roleplay night.
- A cancelled night, a roster with a bench and a few hand-placed players, a night with its own role slots, and some "what's new" diamonds to hover.
- One busy day to show how the Calendar handles several events at once.

Nothing in demo mode is saved or synced to your guild. Invites and the game calendar are switched off too.

---

## Commands

| Command | What it does |
|---|---|
| `/evc` | Open or close the window |
| `/evc upcoming` · `calendar` · `officer` | Open a specific tab |
| `/evc settings` | Open the Settings page |
| `/evc demo` | Turn demo mode on or off |
| `/evc sync` | Ask guildmates for the latest events now |
| `/evc time server` / `local` | Show times in server time or your local time |
| `/evc skin tavern` / `simple` / `classic` | Switch the look (applies after /reload) |
| `/evc decor still` / `moving` | Turn the tavern props' animations off or on |
| `/evc minimap` | Show or hide the minimap button |
| `/evc calstatus` | Show how the open event matches the game calendar |
| `/evc status` | Your guild, how much is saved, how many guildmates with the addon you've heard from, and your officer / raid leader status |
| `/evc help` | List all commands |

---

## Where your data is stored

```
World of Warcraft\_forever_\WTF\Account\<YOUR ACCOUNT>\SavedVariables\EverCalendar.lua
```

- **Shared only with your guild.** EverCalendar syncs events and signups with guildmates who have the addon, using the game's hidden addon messages. Nothing goes to any website.
- **Each guild has its own calendar.** Events are saved per guild, so alts in different guilds each see their own guild's calendar. If you leave a guild, its calendar stays saved and comes back if you rejoin. Characters without a guild see an empty calendar.
- **Cleans up after itself.** Signups and per-night changes are deleted 60 days after the night. One-time events are deleted 60 days after their date, and ended weekly events 6 months after their last night. Schedules, presets and rank settings stay until someone deletes them.
- **Updates keep your data.** Updating the addon only replaces `Interface\AddOns\EverCalendar`.

---

## Good to know

- **You need to be in a guild.** EverCalendar is a guild calendar. Without a guild there's nothing to show or sync, but `/evc demo` still works.
- **Members can sign up whichever way suits them.** With the addon, they answer in EverCalendar and pick their roles. Without it, they answer in the game's calendar, and it shows up in the roster just the same.
- **Light in the background.** With the window closed, EverCalendar only checks in now and then: a guild roster refresh every 2 minutes, a look at the game calendar every 5 minutes and a sync check-in every 15 minutes. Sync messages go out at a gentle pace, so they never crowd the game's own traffic. The tavern art and animations only run while the window is open.
- **Published events are always visible.** The game keeps its calendar on Blizzard's servers, so anything you publish there can be seen any time, even when no one with the addon is online. Sync between addon users happens whenever two of you are online together.

---

## Feedback and bugs

Found a bug or have an idea? Open an issue at **https://github.com/Ctrl-Z-Creations/EverCalendar/issues**. A screenshot plus a description of what you were doing helps a lot. If you use BugSack, include its error text too.

## Support

EverCalendar is free and made by me, Sylverbenry of Ctrl+Z Creations. If it's earned a spot in your addon folder, you can support me at **https://ko-fi.com/ctrlzcreations**. Thank you!

## Credits

A big shout-out to **Hermann S Designs** for the **Goodmountain** font and its World of Warcraft-inspired icons, used in the images on this page: **https://github.com/Hermann-S-Designs/Goodmountain**

EverCalendar includes these libraries: **LibStub**, **CallbackHandler-1.0**, **LibDataBroker-1.1** and **LibDBIcon-1.0**. Thanks to their authors.

## Disclaimer

This addon was crafted with the assistance of AI. I am a designer by trade, not a programmer or coder. AI allows me to bring my ideas to life.
