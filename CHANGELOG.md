# Nucleus Changelog

## 2.0.2 (2026-12-27)

### New

- Buff Tracker and Buff Reminder (Forever): click an icon to cast the buff or use the item. Works out of combat, only for spells and items you have.
- New option Own color at full health for the health bar: full players get their own color and switch back to the normal color as soon as they take damage.
- New option Keep the name color when dead for the Name indicator, for example to see the class of a dead player and decide whom to resurrect first.
- Hunters (Forever, Classic and TBC): the own pet frame now shows the happiness of the pet (Indicators > Pet Happiness, on by default). The setting is only visible while you play a Hunter.

### Fixes

- Debuffs are no longer shown twice when several filters are ticked with match any (Retail and Forever).
- Test mode: with Custom sorting and Groups per row, the preview now sorts every raid group on its own, like in a real raid.
- Missing Buffs is no longer shown on pets (Forever), since raid buffs do not work on them there.
- Your own pet frame no longer causes a blocked action error or fades out when combat starts. Its range is now only checked out of combat.
- Added the missing translations, for example Eating, the Help / FAQ, Private Marker and the Duration filter.

## 2.0.1 (2026-12-21)

### Performance

- Better performance in large raids: health changes only repaint what follows health, and less work is done on aura events in combat.
- Smaller lag spike at the start of combat: the frames are now repainted in small portions, as they already were at the end of combat.

### New

- New option Duration filter for the buff, debuff and crowd control rows (Retail and Forever, off by default): show only auras with a duration, or only those up to 5, 10 or 30 minutes, for example to hide a rest bonus.

### Fixes

- Health bars update more reliably: one frame with an error no longer stops the other frames from updating, and the health is read once more after a change of the maximum health.
- The Frame height can now be set up to 300 (was 120), useful for frames with a vertical fill.
- The Summon icon of the Status indicator shows a pending summon for two minutes at most, so a state the game keeps by mistake no longer stays on a player for the whole raid (Retail and Forever).
- The Drinking and Eating status of your own frame is read directly from your own buffs, so it also shows when a party member is already in combat (Retail and Forever).
- Oath of Light is now always offered in the spell list of the Click-Casting (Forever).
- The move handle of the Spotlight now shows next to the handle of the group while the Spotlight is on, so it can be found without switching the Editing bar.
- Click-Casting with keys or the mouse wheel no longer stops working while you hover a frame and another frame disappears, such as a pet or a player who leaves.
- The tabs and the buttons at the bottom of the options window adapt their width to the text of the language, so long labels no longer overlap.

## 2.0.0 (2026-12-07)

### New

- New option Hide my own heals under Heal Prediction (Retail and Forever): the bar then shows only the heals that other players are casting on a unit.
- New option Own heals in another color under Heal Prediction (Retail and Forever): your own part of the prediction gets its own color.
- New option Not on my own frame under Fade at Full Health: your own frame can be left out of the fade.
- Role Icon: the Icon Style now shows the three icons of the chosen style, and there is a new style Tiny with the game's own art.
- New state Eating for the Status indicator: shown when someone only eats. If they eat and drink, Drinking is shown. Missing food and drink ranks were added, so they are recognized too.
- New option Bar animation under Appearance > Texture (Retail and Forever): Smooth lets the health and power bars glide to a new value. The default is None.
- Changelog entries from 2.0.0 on are clickable and jump to the setting they belong to.
- New slider Window Opacity under General > Options Window: the options window can be made see-through.

### Fixes

- The move handle follows the group in use (party or raid) while the options are closed, so it no longer shows Raid Frames in a party.
- Group pet frames follow Show when solo of the group frames, so they no longer stay on screen when the group disbands.
- Pet frames now fade when out of range: group pets follow the range of their owner, your own pet fades beyond about 28 yards.
- Missing Buffs no longer shows false missing buffs on the whole group when a mob is pulled: while anyone in the group is in combat, the last known state is kept (Retail and Forever).
- Custom indicators can no longer watch debuffs (Retail and Forever): the game hides which debuff is on a group member in combat. Existing debuff indicators are switched off. For your own debuffs, use a Debuffs row with Cast by me.

## 1.1.9 (2026-11-26)

### New

- New in Missing Buffs: Warn below (minutes left). A buff that is about to run out shows up again with its own highlight (border, glow, pulse or the new blink), set apart from the highlight for a missing buff, so you can rebuff in time. The new Blink highlight can also be used for missing buffs, in the Buff Tracker and in the Forever Buff Reminder.
- When Clique is installed, the Click-Casting tab shows a warning and a new option Use Clique for click-casting. With it on, Nucleus lists its frames with Clique and no longer applies its own click-cast bindings. Switching it on or off asks for a reload.
- MiniAuras (formerly MiniCC) support: Nucleus hands its group frames to MiniAuras, so its CC, defensive and important spell icons can show on Nucleus frames (Retail and Forever).
- New Private Marker indicator (Indicators > Private Marker, off by default): a marker icon that only you see. Hold the chosen keys and click a frame (default Alt + Ctrl + right click). Each click shows the next icon, after the last one it is removed. Nothing is sent to the group.

### Fixes

- The move handle no longer starts a move in combat, and the game no longer remembers the frame position on its own. This may fix raid frames not following the handle.

## 1.1.8 (2026-11-24)

### New

- New Debuffs filter Cast by me: with Show all debuffs off you can now combine it with Dispellable to see what you can dispel plus your own debuffs such as Weakened Soul. Set Cast by to Anyone for this, otherwise it narrows every filter.
- New option Highlight my auras on the Buffs / Healers row: with Only my auras off, buffs you cast yourself get a coloured border (colour and thickness adjustable), so you can tell your Renew from another priest's.

### Fixes

- The Low Mana tag no longer flashes on druids who shift into Bear or Cat form (it is hidden while the shown power is not mana) (Retail and Forever).
- The Utilities page no longer stays empty when one of its blocks fails to load: the other blocks still show, and the error is printed in the chat.
- A dead player's health bar no longer stays filled on some frames: the frame now refreshes as soon as someone dies or is resurrected, and a dead player's bar is always empty.
- Key and mouse wheel click-cast bindings could stay active on a frame after the mouse had left it. They are now cleared as soon as the mouse is over no unit, and out of combat as soon as the mouse is no longer on that frame.

## 1.1.7 (2026-11-21)

### New

- The Help / FAQ has a new entry on how to switch on the pet frames and change them.

### Fixes

- The Low Mana tag no longer shows on players who are dead or offline (Retail and Forever).
- The Missing Buffs settings page can be scrolled to the top again. It started a little too high after the highlight settings were added.

## 1.1.6 (2026-11-20)

### New

- Health Bar Color has a new option Inverted colors: the class color fills the whole bar and a dark layer covers the health that is left, so missing health looks brighter. The darkness of the layer can be changed (Appearance > Health Bar Color, off by default).
- New Forever Buff Reminder tool (Utilities > Forever Buff Reminder, off by default, WoW Forever): icons for your own missing buffs, with a block of settings for each reminder: Camp Benefits, Sleeping Bag, Well Fed, Find Treasure, Mage armors, class buffs and weapon buffs. Each one can be switched on its own and has its own Show in, and the icons can get a highlight (border or glow). Sleeping Bag, Well Fed and weapon buffs can warn before they run out and show the time left, and for weapons you pick what each hand should have. Nothing is shown in combat or in PvP.
- The Buff Tracker icons can get a highlight (border or glow), set under Utilities > Buff Tracker (off by default).
- Water Shield was added to the spells you can pick for the Buffs row (WoW Forever).

### Fixes

- The What's new window and the Changelog tab no longer let long entries overlap each other.
- The option Include heal over time (Heal Prediction) was removed. It needs the game to report heal over time, which it does not, so it never showed anything.
- Cyrillic names no longer show as squares on clients that are not set to Russian. Names with Cyrillic letters use a Blizzard font that has them, whichever font is chosen.
- Reverse growth now pins the frames to the edge they grow away from, so a part-full group keeps its place and grows upward (or to the left) from the anchor point. The move handle sits on that edge. Frames of players with Reverse growth already on may sit in a different place after the update.

## 1.1.5 (2026-11-19)

### New

- The unit tooltip of a frame can now list your click-casting bindings, like Shift + Left Click: Renew (Tooltip settings: Show click-casting bindings, off by default, with an option to hide the target and menu bindings) (Retail and Forever).
- Class colors: pick your own color for each class and darken all of them with a slider (Appearance > Color > Class colors), for example to tone down the white of Priests (Retail and Forever).
- Utilities: every tool now has its own block with all of its settings, and each block can be folded shut with a click on its header. The header shows whether the tool is on or off.
- New Buff Tracker tool (Utilities > Buff Tracker, off by default): a movable display of who is missing which raid buff you can cast. Right click it to tell the group or raid, as one message or one per buff, with message texts you can change. When nothing is missing it hides, shows a text or shows dimmed icons. Names in the tooltip use the class colors. Optionally it follows the buffs of every class in the group, not only the ones you can cast (off by default), and it also knows the single Paladin blessings.
- The Missing Buffs highlight has new settings for thickness, line length, speed and distance (Indicators > Missing Buffs).
- Missing Buffs can now be limited to your own frame or to the other players, and your own frame can use its own placement (Indicators > Missing Buffs: Show for and My frame).
- The list on the Indicators tab now has a search box, an All / On / Off filter for entries that are switched on or off, and a star on every entry to pin it to the top of the list.
- New Help / FAQ window: the ? button in the title bar of the options opens short answers to common questions, such as moving frames, copying settings, importing from Cell and reporting bugs.
- Test Mode has a new settings button next to its arrow: choose which indicators and aura rows the test frames show, so the preview stays easy to read when many are switched on.
- New Low Mana indicator (Indicators > Low Mana, off by default): shows a tag on frames whose mana is under a threshold. Options: threshold, who it is shown for (healers, healer classes or everyone with mana), your own text, blink, position, size and color (Retail and Forever).

### Fixes

- Auto Switch now follows the role you pick in the group (role selector or group finder), so a Healer or Tank profile switches when you change your role (Forever).

## 1.1.4 (2026-11-18)

### New

- The Health Text can now also show the shield and the heal absorb next to the health, for example 1,272 +282 with the shield in green. Shield text and Heal absorb text each have their own format, color and prefix (Indicators > Health Text, Retail and Forever, off by default). Where the game hides the numbers they are shown side by side instead of added up.
- Missing Buffs can now highlight the missing buff icons with a colored border or a glow (Indicators > Missing Buffs: Highlight and Color, off by default).
- Heal Prediction has a new option Include heal over time (Appearance > Shield > Heal Prediction, Retail and Forever, off by default): it reads the incoming heals from the game's prediction calculator, which may show Renew and other heal over time spells. Not tested yet.
- The Status indicator now has a Position setting with the nine spots of the other texts and an X offset (Indicators > Status). It replaces Anchor and Alignment, your current placement carries over.
- The Cell import now carries over the shield and heal absorb text of the Health Text (Retail and Forever).

### Fixes

- Hide own debuffs on my frame no longer switches itself back on after a reload (Retail and Forever).
- The move handles of the frames and tools no longer show up on top of the world map and other windows while the frames are unlocked.
- The search list now closes with one click instead of reappearing while the settings are still being indexed.

## 1.1.3 (2026-11-15)

### New

- New option Fill direction (Appearance > Color > Texture): the health bar can fill from left to right, bottom to top or top to bottom. Heal prediction, shields, overheal, the dispel highlight and the custom indicator health areas follow the fill.
- The Appearance tab now shows three example frames beside the options window, at the real size of your frames: 50% health with a shield and heal prediction, health changing from dead to 100%, and a frame out of range.
- Level Text has a new Class color option (Indicators > Level Text, off by default) that colors the level by the unit's class.
- Dead units now show a gray Dead text in the middle of their frame (Appearance > Color > Show Dead text, on by default).
- New options Bar opacity and Background opacity (Appearance > Color > Health Bar Color): make the filled part of the health and power bars, and the empty part with the frame background, see-through.
- New aura tooltip position Beside the aura icon (Retail and Forever, Tooltip settings), plus Aura tooltip offset X and Y sliders to move aura tooltips (also with At the frame and At the mouse cursor).
- New options to hide the Target and Mouseover borders or make them see-through (Appearance > Color > Border): Show target border, Show mouseover border and an opacity slider for each.
- The Status indicator can now show the time since a unit died next to Dead and Ghost, like it does for AFK and Offline (Show timer).
- The settings search now also finds settings that exist only for the other of Party and Raid, such as Raid groups, with the mode in brackets. Picking one switches to that mode.

### Fixes

- I tried to hide the Improved Rested Bonus debuff in the Crowd Control row (Retail and Forever).
- The Status Icon is now drawn above the name and the other texts instead of underneath them.
- Show spell icons and the Dispel type icons of the Dispellable Debuffs row can now be shown at the same time (Retail and Forever). The type icons keep their own position settings.
- Light's Vigil (all three ranks) now shows up in the Buffs spell list (Forever). Tick it under Paladin.
- Wild Growth, Lifebloom, Riptide, Earth Shield, Divine Aegis and Sacred Shield now show up in the Buffs spell list (Forever). Tick them under their class. All but Sacred Shield are on by default for new profiles.

## 1.1.2 (2026-11-13)

### New

- New Aura sounds (Retail and Forever, Indicators > Aura sounds, off by default): plays a sound when an aura with a chosen spell ID appears, disappears or gains a stack on a group member. The game plays the sound itself, so it also works in combat. Thirteen sounds are included, and your own .ogg or .mp3 files can be added to the list.
- New Cast Bar indicator (Retail and Forever, Indicators > Cast Bar, off by default): shows the spell a group member is casting as a bar on their frame, with an optional icon, spell name, spell target and time. It flashes when someone interrupts a cast, can color casts, channels and non-interruptible spells and can sit inside or outside the frame.
- New option Hide own debuffs on my frame (Retail and Forever, Debuffs rows, on by default): hides debuffs that come from yourself on your own frame, such as the rested bonus. It applies when Cast by is set to Anyone or Me.
- The Buffs indicator is now called Buffs / Healers.

### Fixes

- Prayer of Mending (all three ranks) now shows up in the Buffs spell list (Forever). Tick it under Priest, new profiles have it on by default.
- Holy Shock and Holy Prism are now listed when choosing a spell for click-casting. The game counts them as harmful spells, so they had been left out.

## 1.1.1 (2026-11-12)

### Fixes

- Fixed the Appearance page going blank when the Enabled tick under Layout was clicked. It is now rebuilt right away.
- The cache of full character names (name and surname) is now limited in size, so it no longer keeps growing during long sessions. (Forever)

## 1.1.0 (2026-11-12)

### New

- New Overheal display for the heal prediction (Forever, Appearance > Color > Overheal, off by default): shows how much of an incoming heal goes beyond full health, either extending past the right edge of the frame or as a thin bar at the edge for frames that sit side by side.
- Pet frames are easier to find: the group and raid overview has ticks for the own pet and the group pet frames, and the search finds the pet and NPC frames from any group.
- New Font outline has a Shadow choice (name, health text and the Status pill): a soft drop shadow instead of an outline.

### Fixes

- Fixed a Lua error when the game hides a character's surname (a secret value), for example in instances: the surname is now checked for that before it is compared. (Forever)
- Fixed the Enabled tick of the pet frames showing the old state on another page after it was switched in a different place (for example Pet frames in General and Enabled under Appearance).
- Fixed the text position of Name, Health Text and the other texts: after changing it in the options the text of the frames stayed aligned the old way (for example left instead of centered) until a /reload.
- Fixed Smart resurrection for Druids in Forever: Revive was not recognized because the game uses another spell ID for it, so the combat resurrection Rebirth was also cast out of combat. Resurrection spells are now also found by their name. (Forever)
- Fixed the power bar still showing on your own frame for a role that is switched off in Power bar by role (for example Damage dealer on a Retribution Paladin), because without a group the game assigns no role. Your specialization's role is used now. (Retail)

## 1.0.9 (2026-11-09)

### New

- New Party Target Frames (Forever, off by default): the target of each party member shows next to that member's frame. Pick which roles get one with the Tank, Healer and Damage dealer ticks. Only in a party, not in a raid. You find it under Editing > Pets / NPCs > Party targets.
- New Power Bar colors by resource (Indicators > Power Bar > Colors by resource): with Bar color set to Custom color, each resource can have its own color. Retail lists all its resources, the Classic versions Mana, Rage, Energy and Focus. A resource you do not change keeps the single custom color.
- New Move handles can show only under the mouse (Move handles > Show only on mouseover). The handle is invisible and appears when the pointer is over its spot.

### Fixes

- Fixed an "[ADDON_ACTION_BLOCKED] ... SetPropagateKeyboardInput()" message when keys are pressed with the options window open during combat.
- Click-Casting: the Bindings for list now opens on the specialization in use when it has its own bindings, and a hint with a button appears when edits under All specializations would not apply to it. (Retail, Forever)
- Removed the welcome window shown on the first start, and the /nucwelcome command with it.
- The spacing and row spacing of the aura rows (Buffs, Debuffs and the others) and of custom icon indicators can now be set up to 200 instead of 40, so icons can sit far apart.
- Fixed the Raid Marker indicator not showing on the frames when the game hides the marker value, for example your own marker staying invisible on your frame. (Retail, Forever)
- Fixed a Lua error "attempt to compare field '_drawnGuid' (a secret string value)" on Spotlight frames after targeting units whose identity is hidden, repeated on every update.

## 1.0.8 (2026-11-07)

### New

- New Separate profiles by raid size (Profile > Auto Switch, off by default): a raid can switch to its own profile for up to 10, 11 to 20 or 21 to 40 players. Sizes without a profile keep the normal raid rules.
- New profiles now keep every raid group on its own fixed place by default, so groups that are not full no longer close up. Existing profiles keep their setting (Raid > Size > Groups per row).
- New The Debuffs rows now show debuffs cast by players too (for example Weakened Soul) on new profiles. The Bloodlust-type exhaustion debuffs and the rested bonus cooldown stay hidden. The Bloodlust exhaustion debuffs can be shown again with Show Bloodlust exhaustion on each Debuffs row. Existing profiles keep their "Cast by" setting.
- New Smart resurrection is now in Forever too (Click-Casting tab, off by default): a click with a spell binding on a dead player casts your class's resurrection instead, in combat also its combat resurrection where the class has one. Living players still get the bound spell. (Forever, Classic Era, Anniversary)
- New A warning when a click-casting binding uses the game's self-cast key (Alt by default): a click with that key casts on yourself, so the binding never reaches the frame you click. Nucleus asks once and can turn the self-cast key off for you.
- New Power Bar color (Indicators > Power Bar > Bar color): the game's power color as before, the class color, or your own color.
- New Power Bar position (Indicators > Power Bar): bottom, top, left or right. Left and right make it a vertical bar, and Thickness sets how wide it is.
- New Show aura tooltips (Tooltip tab, off by default): hovering a buff or debuff icon on the frames shows that aura's tooltip. Clicks on the icons still go to the frame.
- New Threat Icon indicator (Indicators > Threat Icon, off by default): threat as a colored square on the frame, yellow / orange / red, with the first level and a blink optional.
- New Click-Casting bindings can be moved up and down with the arrow buttons next to each row.
- New Click-Casting spell list: every spell with ranks has a "Highest rank" entry that always casts the best known rank, so it can be set for single spells (Forever, Classic Era, Anniversary).
- New Custom indicators can be deleted with a right click on them in the list. Each one now shows what kind of indicator it is, and the type icons are sharper.

### Fixes

- Fixed the Missing Buffs list showing buffs the game does not have (a red question mark icon) and mixing spell names of the game language with the addon language. The names now follow the game's spell names (Forever, and the naming also on Classic Era and Anniversary).
- Fixed the range fade of Spotlight frames graying out target, focus and target-of-target units even when they stand next to you.
- Fixed Missing Buffs flashing up at the start of a fight when the game would not let the addon read a member's auras (Forever).
- Fixed the target markers of the Marks tool not reacting to clicks when the game fires secure buttons on key press (Forever).
- Fixed the group and raid frames ending up diagonal or half-moved after switching the orientation between vertical and horizontal (or other layout settings), which needed a /reload: the old frame anchors are cleared and the header is updated once after all its settings are in place. This also fixes the frame height or width not applying after such a change.
- Fixed a Lua error "attempt to compare field 'class' (a secret string value)" on frames of units whose class is hidden, for example a Spotlight frame on the target while targeting NPCs in Timewalking dungeons, which repeated until the game crashed (Retail).

## 1.0.7 (2026-10-22)

### New

- Click-Casting (Forever, Classic, TBC): new option Always cast the highest known rank, so a bound spell like Renew uses the newly trained rank without picking it again. Penance can now be picked as a spell binding (Forever).
- New Raid Role Icon indicator (off by default): shows the main tank and main assist of the raid with Blizzard's icons, each one switchable.
- The Leader Icon now also shows promoted raid members (assistants) with Blizzard's assistant icon. The leader keeps the crown. New option Show raid assistants turns it off.
- New Smart resurrection (Click-Casting tab, off by default, Retail): a click with a spell binding on a dead player casts your class's resurrection instead, in combat also its combat resurrection. Living players still get the bound spell.
- New /nuctaintlog command: switches the game's taint log on or off, for bug reports about blocked-action errors.

### Performance

- Less CPU in raids during fights: aura changes only look up the frames of the unit they belong to instead of going through every frame several times, and custom indicators are no longer redrawn on every aura change when the game's aura engine handles them.
- Less CPU with many nameplates: the indicators ignore unit events of units that have no frame (enemy nameplates, targets, bosses) at once, and a retarget only updates the frames when a group member changed target.
- Less CPU: the indicators and the aura cache only listen to unit events of units that have a frame (registered per unit), so events of enemy nameplates, targets and bosses no longer reach Nucleus at all.

### Fixes

- Fixed Missing Buffs showing every buff as missing for the rest of a Mythic+ run once the key started: when the game refuses to read a unit's auras, the indicator now shows nothing instead of treating them as gone (Retail).
- Fixed a drop-down showing an old value after switching panels, for example the Frame type of the pet frames still reading NPC companions after a change to Own pet.
- Group and raid frames: the header update is now started by the game itself instead of being called from our code, to avoid blocked-action errors after combat (Retail, Forever).
- A Lua error in one part of Nucleus no longer stops the rest of an update: the Frame type drop down for pets and NPCs no longer gets stuck on the old page when something fails while switching, and the error is reported.

## 1.0.6 (2026-10-19)

### New

- Spotlight, own pet and group pet frames have separate settings for hanging on the group frames and on the raid frames (Attach to group frames, Attach to raid frames): each one has its own switch, side and offset, so a frame can be attached in one and free in the other.
- New Centered growth direction for aura rows and custom icon indicators: the icons spread to both sides of the anchor point, for example below or above the frame.
- Health Text: new Hide at full health option that blanks the text at 100% in every format (before, only Deficit was empty at full health).
- New What's new window: after an update it shows the changes of the new version once. It can be switched off under General > Interface (Show what's new after an update). /nucnews opens it again.
- Range by spell (Appearance > Range, off by default): the range fade is measured with a friendly spell of your class, for example your heal, so frames fade at that spell's range (Retail).
- Master profile: Nucleus asks whether to create a backup of a profile when it starts following the master, and before Sync now.
- Dispel type colors: new buttons for colorblind-friendly colors and for the default colors.
- Profile templates: when you create a new profile (Profile tab), you can start from Healer raid, Tank / DPS raid, Group (5 players) or Large raid (40 players) instead of the plain defaults.

### Fixes

- Test mode shows the raid frames as the host of attached Spotlight and pet frames too.
- Fixed a Lua error from the power bar of a Spotlight frame whose unit does not exist (for example Target without a target).
- Fixed Group pets staying on the party and raid frames after Enabled was switched off while they are attached to their owners.

## 1.0.5 (2026-10-17)

### New

- Master profile (Profile tab): other profiles can follow a master profile. Changes made while the master is active are copied into them, only in the parts you tick (appearance, indicators, auras, sizes and more). Everything else stays per profile.
- Spotlight, own pet and group pet frames can hang on the party or raid frames (Attach to group frames): you set side and offset, and they stay in place when the group grows or turns into a raid.
- New Cooldown animation card under Appearance > Layout: set the animation style (top to bottom or spiral) once for all indicators (Global) or per indicator. With Global the setting is hidden in the indicators. In Classic Era and TBC it affects the aura rows only.
- Aura rows have a Glow option: around each icon or around the whole unit frame, with style, color, line length, thickness, speed and distance (Retail, Forever).
- Spotlight: new button to add your current target by name.
- Cooldown spell lists have Select all and Select none buttons.
- Names with Chinese, Japanese or Korean characters are shown with a font that has them instead of empty boxes.
- The Move handles settings moved from General to their own page under Position.

### Performance

- Less CPU in groups and raids: the range fade follows the game's range events plus one slow shared check, instead of a timer on every frame. The range check interval now acts as a minimum of 0.5 s for that check.
- Less stutter after combat: Click-Casting bindings are only rewritten when they changed, the frames are only restyled if the group changed meanwhile, and the work that waited for the end of the fight is spread over a few frames.
- Less stutter after combat: auras are only scanned again for units whose data changed in combat, a few per frame (Retail, Forever).
- Less memory when profiles switch while the options window is open: its pages are kept per profile instead of being built again.
- Less memory while dragging sliders of custom indicators and aura rows (Retail, Forever).

### Fixes

- Fixed a short stutter every few seconds while the options window is open (the memory read-out).
- Fixed Hide in combat (Role Icon, Missing Buffs, tooltips) hiding one frame after the other at the start of a fight: they now follow the player's combat state at once.

## 1.0.4 (2026-10-16)

### New

- Raid groups can be laid out on a grid: Groups per row, Row spacing and Group flow give every raid group a fixed place, so for example groups 5 and 6 appear beside the first four rows (off by default).
- New settings search in the options window header (or Ctrl+F): type part of a setting's name, in your language or in English, and click a result to jump to it.
- Click-Casting presets: save the current bindings under a name and load or delete them later (per class, shared by all profiles). Resurrection spells now appear in the spell list as well.
- New aura rows (off by default): Debuffs 2, 3 and 4, each with its own filter, position and look, and Defensives & Externals, which shows both cooldown lists in one row.
- Utilities: the pull timer can show remaining or elapsed time (also with the total) and say Go! or 0 when it ends. Ready & Pull, Battle Res and Marks get a background, border, opacity and strata, and an option to show them only on mouseover.
- New Death Report utility (off by default): says when a group member dies, for you only or in the group chat, optionally only during encounters and only for tanks and healers.
- Health Bar Color has a Dead color for the health bar of dead or ghost units.
- Bar textures and fonts that other addons register with LibSharedMedia-3.0 can be chosen under Bar texture and in General > Fonts.
- New Debug console (General > Interface > Debug console, off by default): logs internal Nucleus messages into its own window.

### Performance

- Less CPU in groups and raids: power events are only used while a power bar or power text is shown, events for one unit within a frame are handled together, and indicators find their frames through a lookup.

### Fixes

- Party, raid and pet frames are no longer created in the middle of combat after a login or /reload. They appear when the combat ends.
- Fixed Lua errors from the raid marker indicator, the marker bar and group pings when the game hides a value (Retail, Forever).

## 1.0.3 (2026-10-14)

### New

- Stack and timer text of the aura rows and custom indicators: choose the anchor point and the text color.
- Name: new Max characters option to shorten long names.
- New Column spacing option for the raid and group pet frames: the gap between the columns (the raid groups), next to Spacing between the frames of a column.
- Raid can use the Group's settings: in the Position tab, appearance, indicators, aura rows and custom indicators can each be shared between Group and Raid, so a change in one changes both.
- New Position tab: where the frames sit (anchor point, X / Y, centering, attach to owner) and copying settings between Group and Raid. The General card with the move handle settings is called Move handles.
- Block indicators show the cooldown animation, stack count and remaining time again (Retail, Forever).
- Cell import: icon, text and row positions that use a different anchor on the indicator than on the frame, rectangular icon sizes, icons per line and spacing of custom icon rows, and the Spotlight size now convert correctly.
- Hide Blizzard frames also hides the raid / party preview frames in Edit Mode and frames that ignore their container's transparency. The new /nucblizz command lists what is still visible.

### Fixes

- Fixed the Position of the icon indicators (Role, Class / Spec, Leader, Ready Check, Raid Marker, Status Icon, Combat Icon) and "Show all classes" of the Buffs row being reset after a reload.

## 1.0.2 (2026-10-13)

### New

- Dispel spells such as Dispel Magic appear in the Click-Casting spell list.
- Click-Casting: the Item list shows your equipped trinkets and other usable equipped items, bound by slot so they follow a swap and work in combat.
- New "Font outline" option (thin, thick, none) for the name, health text and status indicators.
- "Cast by" choices (me, anyone, others) for custom indicators and the Debuffs row, so debuffs cast by players such as Weakened Soul can be shown.
- General tab split into "All profiles" and "Per profile" sections. Tooltip, Click-Casting, Utilities and Spotlight can be shared by all profiles. New tooltip position option.
- Frame position: anchor point, X / Y values and centering per group. A middle anchor point grows the group from the middle.
- Test Mode: a menu next to the button previews several groups at once, and the preview follows Group by and Sort.
- Frames redraw right away when a group member leaves. Spotlight units can be moved up and down. Auto Switch has a Battleground (10) rule.
- Missing Buffs: Shadow Protection added, and each Blessing can be switched on or off. (Forever, Classic Era, TBC)
- Smaller changes: one "Move tools" switch, Spotlight in Copy settings, larger group name offsets, X / Y names for Attach to owner, "Group" instead of "Party" in English, no duplicate movers in Test Mode, the language follows the game by default (it was German). Marker buttons set marks through /tm.
- Retail: NPC frames are on by default and show friendly boss units (such as the end boss of Temple of Sethraliss) next to the group frames. Companions stay among the group frames unless "Move companions here" is on. New /nucnpc command.
- First version of Classic Era and TBC support, so far tested only by the author: simpler than Retail and Forever (no ping, heal / shield prediction, private auras or targeted spell bars), spells match by name so every rank works, plus a Targeted Spells indicator that only exists there.

### Fixes

- Fixed the health bar gradient falling back to the class color while health is hidden. Fade at Full Health also works then.
- Fixed Attach to owner, the time text color and decimals, and the Glow distance being reset on every login.

## 1.0.1 (2026-10-12)

### New

- Click-Casting: mouse wheel, keyboard keys and extra mouse buttons (6 and up) can be bound. Macros fire reliably.
- Frame width updates the header and the shield, heal prediction and absorb bars right away.
- Icon rows and custom indicators: new "Icons per row" and "Row spacing", a larger spacing range, and fixes for Anchor and size.
- The indicator preview shows the configured frame size and your class color.
- Test mode shows up to 8 raid groups, follows the group selection and custom sorting, and uses a 1 tank / 1 healer / 3 damage dealer party.
- Move handles: smaller and resizable, a "Bar" style, X / Y offset, ALT-only drag mode, only the edited group is shown. Party and raid frames can be moved in combat.
- The minimap button is a standard LibDBIcon button, so button managers can group it.

### Fixes

- Fixed the "Reload now" button after changing the language.

## 1.0.0 (2026-10-08)

- First Release
