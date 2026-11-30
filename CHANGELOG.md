# Changelog

Version 1.0.0 was developed in numbered builds on game version 2.5. "Flown" means the build was flown in game; "not flown" means compile-checked only.

## build 25 BETA - 2026-11-30
### Changed
- Released as a beta (pre-release).
- Setting defaults set to the values the mod is flown with: Excalibur livery Saburo Arasaka, Atlus Trauma Team, Manticore NCPD, Surveyor MaxTac, Valgus MaxTac; seat back left; getting out in the air allowed; control hints always; vertical speed 300; autopilot speed 130; engine volume 40; debug log on. Settings you already changed in Mod Settings keep your value.

## build 25 - 2026-11-29
### Changed
- Double tap `K` (fetch): up to 150 m away, when rays along the way hit nothing, the aircraft flies straight to the spot at the height it is at (at least 6 m over the spot and its own ground; if that line is blocked, the lowest clear one of nine heights 5 m apart), moving sideways or backwards at up to 12 m/s and turning to the landing heading on the way. Before, the cruise phase climbed 20 m for every radar contact within 300 m, so a 7 m fetch next to buildings went up to 181 m. Further away or without a clear line: the old route.
### Added
- Temporary landing trace in the game log: on the last 4 m of a landing ten lines a second (height, position, reported and asked sink rate), and for 3 seconds after the hand-back. It is there to find why some landings are handed back in the air.

Compiles on 2.5 (0 errors; the 7 warnings come from other mods). Flown on 2026-11-30: charter, flight, autopilot landing in a street, getting out with the aircraft holding its position, send-away (demo recording).

## build 24 - 2026-11-29
### Fixed
- The touchdown test needs the hull to stand still within 2 cm for 0.3 s when it is less than 0.35 m above its resting height, 0.6 s higher up, and never hands back while the hull still rises. In build 23's log, three of your own landings and one fetch had been handed back 0.6 to 2.5 m in the air.
- The door opens when you start getting out, before you leave the seat (new wrap of the exit state's start in `Hooks.reds`). After getting out in the air it closes 4 s later; in flight it closes again if you do not get out within 8 s.

Flown: landings still too hard at times, the fetch climbed high (fixed in build 25).

## build 23 - 2026-11-29
### Changed
- A fetch with no room at your feet says so: "No room for your <aircraft> at your feet (<reason>). It lands N m from you." Where it lands is unchanged.
- Temporary: fetch, landing spot, touchdown, resting height, obstacle, door and follower lines go to the game log with the debug log off too, plus a door trace.

Flown, with the log.

## build 22 - 2026-11-29
### Fixed
- Follower code reworked after a code review of build 21: the game hooks only set request fields and the system's tick does every list change, mount, unmount and teleport (the hooks run on job threads). Getting out on the ground is two steps, unmount and then place the followers once you stand outside; each spot is checked (not in the hull, ground under it, nothing between you and it, 0.9 m apart). After getting out in the air you must stand still on something for 0.5 s before they follow. A send-away waits until they are out ("Your followers get out first."). A wreck or a lost pilot seat takes them out too. Dead or despawned followers no longer hold a seat.

## build 21 - 2026-11-28
### Added
- Followers in the charter: followers within 20 m (an AI follower role targeting you: companions, quest followers; humans and androids) take the free passenger seats when you board, never the pilot seat or yours. They ride along, get out with you and stand near you; after getting out in the air they stay aboard until you are on the ground. Mod Settings "Followers come along", on by default.

## build 20 - 2026-11-28
### Changed
- Touchdown at the resting height: the aircraft is handed back 4 cm above the height its springs carry it at, still sinking at 0.3 m/s, instead of sinking until the hull stopped (the springs then pushed it up: the twitch). The resting height is learned per model; one odd landing never changes it.
### Added
- Obstacle stop on every descent below 12 m: nine rays under the hull see cars, NPCs, dynamic props and ragdolls. Anything 0.35 m above the ground stops the aircraft 1 m above it. After 6 s the charter and the fetch move to another spot, the autopilot climbs and searches again, and your own landing waits.
- Landing-spot searches check the hull outline with a 5 x 3 grid and the same ray, so a parked car is no longer invisible.

Builds 19 to 22 were flown together.

## build 19 - 2026-11-28
### Changed
- The charter lands side-on with its left (door) side towards you, the hull side about 3 m from your feet at your own level (then 5.5 m, then the old 14 to 32 m rings). It turns to that heading while still 8 m or more up and never comes down while you stand under the hull.
- Touchdown without the twitch: a steady 0.4 m/s sink for the last 0.9 m, and the aircraft is handed back to the game as soon as the gear stands on the ground (before, it waited until it was within 4 cm of a remembered resting height that changed between landings). Applies to arrival, fetch, your own landings and the autopilot's pin landing. Letting go of the controls less than 0.5 m over the ground settles it by itself.
- The front-left door opens when you walk up to it and closes when you walk away; take-off, send-away and the fetch close it.
- Getting out in the air puts you beside the hull, 1.3 m clear of its side, and you fall; before, you were left standing on the roof.
- Double tap `K` (second release within 0.6 s) brings a holding or landed aircraft to you; double tap again while it comes stops it. A single tap does nothing now (build 14's tap landed the aircraft 14 to 32 m away). Hold `K` is unchanged.

## build 18 - 2026-11-26
### Added
- Mod Settings "Your seat": front left (pilot), front right, back left, back right (default). You fly from any seat: the flight keys and the pad are read directly, not through the driver controls. Right-hand seats get out on the right. The Atlus has no front right seat, so that choice takes the front left there.
### Fixed
- Take-off switches the vehicle on as well as the engine; the game only does that for a driver-seat mount.

## build 17 - 2026-11-25
### Changed
- Mod Settings "Fly the NCPD Night Hunter", off by default. Off, the mod leaves that vehicle alone and it drives as its quest mod ships it. The author found it broken under the mod's controller; the cause was not looked into.

Builds 17 and 18 compile on 2.5 (0 errors; the 7 warnings come from other mods). The two publication changes below are kept in every later build.

## Changes made for publication - 2026-11-24
- The charter arrival time uses its formula again (dispatch distance over cruise speed plus 30 seconds, between 40 and 300 seconds). A fixed 10 seconds had been left in from testing.
- The debug log is off by default.
- The other author's DLL and archive, and the height map generated from that mod's data, are not part of this repository.

## 1.0.0 build 16 - 2026-11-23
- Stick and confirm button no longer fly the aircraft while a radio list, vehicle list or menu is open.
- Changed call / board / pilot keys apply at once.
- Messages: the "holding until you are on foot" note shows for every charter; an abandoned or destroyed charter shows reason and bill in one message; the restored bill from the last session is shown.

Not flown.

## build 15 - 2026-11-23
- A charter that is sent away climbs above the tallest mapped building on its way out.

Not flown.

## build 14 - 2026-11-23
- Tap the call key on foot: a hovering aircraft flies to an open spot near you and lands.

Not flown.

## build 13 - 2026-11-23
- Hover hold: an aircraft you leave in the air brakes, holds altitude and keeps its engines running.

Flown: works.

## build 12 - 2026-11-23
- The radio plays in the cabin (the aircraft's audio entry gets a radio receiver at runtime).

Not flown.

## build 11 - 2026-11-23
- The autopilot ends only by its own key.

Flown: "works great", radio silent in the cabin; one "departure aborted" fault seen.

## build 10 - 2026-11-22
- No flight input while a list or menu is open (first version).

## build 9 - 2026-11-22
- Autopilot version 2 over a building height map. Vertical speed setting. Pin selection fix.

Flown: the autopilot works.

## build 8 - 2026-11-22
- Flare before touchdown and a clean hand-back to the game's physics. First autopilot (forward checks only). Canopy option, part placement, 28 liveries.

Flown: landing smooth; the autopilot flew into buildings.

## build 7 - 2026-11-22
- Velocity-target control mode instead of force and torque, after the aircraft tumbled.

Flown: first complete flight.

## build 6 - 2026-11-22
- Clean-up when the piloted aircraft vanishes. DLL functions without parameters are only used as whole statements. Idle tick at 4 Hz.

## build 5 - 2026-11-22
- Session-relative clock, touchdown test for a blocked descent, approach watchdog with refund.

## builds 2 to 4 - 2026-11-22
- Fixed: keys did nothing (key callbacks moved to the mod's system object).
- Fixed: the tick stalled after one frame (timed callback with a watchdog).
- Fixed: crash one second after a spawn (every call into the DLL assigns its result).

## build 1 - 2026-11-22
- First install.
