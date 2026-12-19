# EverCalendar

## v0.7.1 (beta)

- **Fixed: the character you're on could be missing from the "Your Signup" list,** so you could only sign up an alt. Right after login the game can report no guild name for a moment, and EverCalendar then forgot which guild that character was in. It now waits for the name, always lists the character you're logged into, and puts back characters that had gone missing, as long as they're in the guild. Nothing to redo: update and log in.
- If the guild's name arrived late, the first guild sync after login could also be skipped. It now waits too.

## v0.7.0 (beta)

- **Custom names for every event, on the game calendar too.** Raids, dungeons, PvP and social events can all have a custom name (Officer > Event Schedule, or Edit Event for one night), for example "Deadmines Speed Run". It's shown instead of the preset name everywhere in EverCalendar, and it's the title on the game calendar, so guild members without the addon see it there. Leave it empty to keep the preset name.
- On the game calendar the preset's code stays on the end: "Deadmines Speed Run (DUN)". That's how every version of EverCalendar recognises the event, so players who haven't updated yet still see it as posted. The game allows 31 letters, so the name box allows as many as fit with the code (25 for a 3-letter code).
- **Renaming an event that's already on the game calendar** changes its title there too when you're the one who posted it: on Save, or with **Update Roster** on the event page. Only whoever posted a game calendar event can rename it there; for everyone else it keeps its old title and stays linked. Rename events in EverCalendar, not in the game calendar.
- Renaming a preset or changing its code (Officer > Event Presets) no longer unlinks events already on the game calendar: EverCalendar remembers the preset's earlier names and codes and still recognises the old titles. Other players need v0.7.0 for this too.
- If you type the code into the name yourself ("Speed Run (DUN)"), it's left off so it doesn't show twice.
- Events without a custom name are posted exactly as before, and titles changed by hand in the game calendar are left alone (keep the code in brackets on the end so EverCalendar can find them).
- Fixed: the event form's Type button cut off "Dungeon", and the Event Presets "Reset to Default" button was cut off.

## v0.6.3 (beta)

- **Fixed: an event could show "not on the game calendar" for one player while everyone else saw it there.** EverCalendar reads the game calendar starting from the month the game's calendar is set to, and that setting is shared with the game's own calendar window and other addons. If it had been left on another month, EverCalendar looked in the wrong months. It now sets the game calendar to the current month before each read. While the game's calendar window is open on another month, it waits and keeps what it last read.
- **Game calendar signups now reach players whose game calendar can't show the event.** When your game calendar doesn't show an event that someone else's does, EverCalendar asks the guild, and a player with the addon whose game calendar shows it sends back who signed up there. Those people appear on your roster with a note saying whose game calendar they were read from, and the event page says "on <name>'s game calendar, not yours". Your own game calendar always wins once it shows the event. This list is never saved.
- Post to Calendar and Publish won't post an event that someone else's game calendar already shows, so a glitch on your side can't create a second copy.
- `/evc calstatus` now also shows what the game calendar read found: the month, the guild events seen, whether the month had to be reset, whether the game hid calendar data, and any list shared by someone else.
- Players need v0.6.3 to share or receive these lists. Older versions ignore them.

## v0.6.2 (beta)

- **Much less guild sync traffic.** Each time someone logged in, reloaded, or every 15 minutes while they played, EverCalendar sent the whole guild every change from the last 3 days again, even when everyone already had them. A guild with several players online could see hundreds of addon messages an hour. Now a sync request carries a short fingerprint of what the player already has, and nobody answers when it matches. Everyone should update: players on older versions still get (and send) the old full answers.
- Sync messages sent during a boss encounter (when the game blocks addon messages) now wait until the fight ends instead of being dropped after about 30 seconds.

## v0.6.1 (beta)

- Fixed: on an event with no location, the **Set a Leader** / **Leader: <name>** button overlapped the date line on the event page. It now sits on its own line under the date.

## v0.6.0 (beta)

- **Add Player:** a new button on the event page lets the Guild Master, officers, Raid Leader ranks and that night's leader put people on one night by hand.
  - **Guild tab:** search the guild roster by name, class, rank or level (60, 50-60, 55+) and add a member with the role they'll play, or **? Not sure** (they get a **?** until you place them). If they answer themselves later, their own answer replaces yours.
  - **Guest tab:** add someone from outside the guild (a pug, or a player from another guild joining a bigger raid): name (and realm if it's not yours), class, an optional note, and their preferred role. Guests show a blue **G** on the roster.
  - Guests go into the role you pick if a slot is open there, otherwise onto the bench. Pick **? Not sure** and they go on the bench for the leader to place with right-click, Move to <role>. Classes with one role (Mage, Rogue, Warlock, Hunter) don't need a pick. The form tells you where they'll land before you add them.
  - **Recent guests** are shared with the guild's officers and raid leaders, so a regular from a partner guild is one click to add again next week.
  - Right-click a guest or someone added by hand to **Remove from Event**.
- **Event page buttons tidied up:** Edit Event (and Reset Slots, when this night's slots were changed) moved next to the event title, and the leader is now a clickable **Leader: <name>** button under the date. The bottom row is Add Player, Invite Roster, Update Roster, Cancel Event and Delete Event.
- Guests are left out of the game calendar checks (they can't be on a guild event).

## v0.5.3 (beta)

- Players who signed up on the game calendar without a role show a **?** until you pick one. Picking it is the right-click menu's **Move to Healers / DPS / Tanks**; the hover now says so. Once you've placed them in a role group, the **?** and the "Role not picked yet" line go away (before, they stayed even after placing them).
- Fixed: a player could show up twice on a roster (for example once in Tanks and once in DPS) when their answer was also on the game calendar and their character list hadn't reached your copy yet. Their game calendar answer is now matched to their own signup.

## v0.5.2 (beta)

- **Moving an event now moves its game calendar copy in place** when you're the one who put it on the game calendar. Change the time with Edit Event (or the time in the event form) and the game event moves to the new time; everyone who signed up there stays signed up, with no reposting and no re-signing.
- If someone else put it there, nothing changes from v0.5.1: the Guild Master can have it removed so it can be posted again, and other officers are told who to ask. Weekday changes on a weekly event still remove and repost.
- `/evc calstatus` now says whether the raid you're viewing can be moved in place.

## v0.5.1 (beta)

- Fixed: the calendar could switch to an old copy of your guild's events (old players, old times, "not on the game calendar"). The game sometimes reports your guild's realm under a different name, and EverCalendar kept a separate calendar for each name. Now there's one calendar per guild. Anything saved under the old names is kept as a backup, and recent changes made there are merged in.
- Fixed: on the officer who posted an event, game calendar signups could disappear from the roster for a while after the event was read.
- Changing an event's date or time in the event form now takes care of its game calendar copy, like Edit Event does: after a second click to confirm, it's taken off the game calendar so you can post it again, and anyone who signed up there stays in EverCalendar's roster. If your rank can't remove it there, EverCalendar tells you who put it there so you can ask them (or the Guild Master).
- The start time in the event form and in Edit Event now also shows the time on your own clock ("= 8:00 PM your time"), so it's clear the form uses server time.

## v0.5.0 (beta)

- **Game holidays on the Calendar tab**, read from the in-game calendar: Darkmoon Faire, Feast of Winter Veil, Lunar Festival, Hallow's End and the other seasonal holidays, the weekly Battleground Call to Arms and the Stranglethorn Fishing Extravaganza.
  - The game's own holiday art: a painting on the first and last day ("Winter Veil Begins", "Winter Veil Ends"), and the lights or bunting along the top of the days in between.
  - Small icons in the corner for Call to Arms (on the day it starts) and the Fishing Extravaganza (Sundays).
  - Hover a day to see its holidays with dates, times, where they are (Darkmoon Faire: Thunder Bluff or Elwynn Forest) and the game's description.
  - Shows even if you've hidden holidays in the game calendar's own filters. Works without a guild and in demo mode.
- **Filters** button on the Calendar tab, with the same options as the game calendar plus Guild Events.
- The day number moved to the bottom-right corner of each day; officers see a soft gold highlight instead of a "+" when hovering a day they can add an event to.
- **Post to Calendar on the event page** now puts just that event on the game calendar, without publishing the earlier ones first. Once it's there the button becomes **Update Roster**, then **Roster Posted** when the game calendar matches the roster. Its tooltip lists anyone who isn't on the game event yet.
- If you signed up before an event was put on the game calendar, your answer button now pulses: click it once to add your answer there too.
- Cancelling or moving an event that's on the game calendar keeps the people who signed up there in EverCalendar's roster, so a restored night doesn't lose them (they need to sign up on the game calendar again).
- Fixed: after an event was removed from the game calendar, its signups from there could still show in the roster until you reloaded.

## v0.4.1 (beta)

- Weekly events now have a **start date**: no more nights filling in the weeks before the event was created. Set it with the new **Starts** field on the weekly event form (it can be in the future, too). Existing weekly events start on the day they were created; save one in Event Schedule to keep that date.
- Raid and dungeon cards no longer show a hard line where the background painting ends.
- The Restore Event button has its own tooltip, and explains that a restored night needs publishing again to go back on the game calendar.

## v0.4.0 (beta)

- First public beta for WoW: Forever.
- **Upcoming** list and month **Calendar** for your guild's raids, dungeons, PvP and social events. Answer Accept, Tentative or Decline in one click, with your roles in order of preference.
- **Automatic roster** by role with a bench; dungeon signups split into groups of 5. Officers and raid leaders can still place players by hand.
- **Officer tools:** weekly schedules, one-time events and drafts, event presets, per-night changes, cancel / restore, end / resume a weekly event, Invite Roster, rank permissions with a Raid Leader rank, and an Edit Log.
- **Sync** between guildmates who have the addon, plus two-way sync with the in-game guild calendar so members without the addon can sign up too.
- "What's new" diamonds on changed events, also on the minimap button.
- Three looks: **Tavern** (default), **Simple** and **Classic**. Characters without a guild get their faction's banner.
- Settings in the window (gear button) and in Options → AddOns → EverCalendar.
- `/evc demo` to try every screen with a made-up guild.
