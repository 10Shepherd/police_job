# Differences from the original script

`police_job` is a modified version of
[ND_Police](https://github.com/ND-Framework/ND_Police) by ND-Framework, which
is itself based on [ox_police](https://github.com/overextended/ox_police) by
Overextended. The jail feature is adapted from ND-Framework's separate
ND_Jailing resource.

This file lists what this version changes relative to ND_Police. It was
written from the modification notes kept while the changes were made, not
from a line-by-line diff, so treat it as a summary rather than a complete
changelog.

Last updated: 2026-12-05

## Summary

| Area                                           | Original                        | This version                                    |
| ---------------------------------------------- | ------------------------------- | ----------------------------------------------- |
| Framework                                      | Requires ND_Core, ESX or QBCore | None; standalone only                           |
| Inventory                                      | Requires ox_inventory           | None                                            |
| Who is police                                  | Job/group from the framework    | FXServer ACE groups, plus being clocked on duty |
| Cuffs, zipties, GSR kit                        | Inventory items                 | No items; gated on duty status                  |
| Jail                                           | Separate resource               | Built in, stored in MySQL                       |
| Callsigns and officer blips                    | Not present                     | Added                                           |
| Locker rooms, shotspotter, shield, spikestrips | Present                         | Removed                                         |

## Removed

- **Framework bridges** for ND_Core, ESX and QBCore. Only a standalone
  bridge remains (`bridge/standalone/`).
- **ox_inventory dependency**, and with it every item check and item hand-out.
- **Locker rooms** (the uniform/outfit menu) and their locale strings.
- **Shotspotter** (zone-based gunfire alerts). A dispatch resource covers
  this better and running both produced duplicate calls.
- **Riot shield** (`client/shield.lua`) and the gun-animation resource it
  depended on. Use a separate shield script and gate it with the
  `isOnDuty` export.
- **Spikestrips** (`client/spikes.lua`, the two `police_job:*Spikestrip`
  server events, the per-officer allowance and its locale strings). The
  `p_ld_stinger_s` prop is no longer registered with `ox_target` and the
  "Deploy spikestrip" keybind is gone. Use a dedicated spikestrip resource
  and gate it with the `isOnDuty` export.
- **Swedish locale.** English only.
- **Character-specific logic** (clearing state on character switch, saving
  outfits to a character). There is no character system here.

## Changed

### Duty

- **Police and EMS duty are mutually exclusive.** `group.management` is in
  `policeGroups` and in `ambulanceGroups`, and `/policeduty` and `/emsduty`
  were independent toggles, so one player could be an on-duty officer and an
  on-duty medic at once -- which gave them two of everything that keys off
  duty: two map blips, an ambiguous job type for `ps-dispatch`, a place in both
  duty counts. Clocking on is now refused while the other job has you on duty,
  with a message saying so, rather than quietly clocking you off it -- that
  resource's own `setDuty` is what clears its blips, its `hud` entry and its
  `dutyChanged` listeners. The check reads the other resource's player state
  bag key, so it is a no-op when that resource is not running.

### Permissions

- Police status comes from ACE groups listed in `data/config.lua`
  (`policeGroups`) instead of a framework job.
- The server checks every player's groups on join, on resource start and
  every `permissionRefreshInterval` seconds, and syncs the result to the
  client as a `policeGroups` state bag.
- The resource registers the `add_ace <group> <group> allow` rule for each
  configured group itself on start.
- New export `refreshPolicePermissions(src)` forces an immediate re-check.

### Items replaced by duty status

- Cuffing, zipties, uncuffing, escorting, searching, GSR testing and
  impounding all require the officer to be on duty. None of them need an item.
- **Evidence has been removed from this build.** Shots no longer drop
  collectable casings or projectiles, and `police_job:evidenceCollected` is
  gone with it. The GSR test is unaffected: it now reports a shot through
  `police_job:markShot` instead of relying on evidence being banked.
- **Searching a player** no longer opens their inventory. Instead the searched
  player is given an input dialog to write down what they are carrying, and
  their answer is returned to the officer together with every weapon found on
  their ped and the rounds in each. Fires
  `police_job:searchedPlayer(officer, target, items, weapons)`. The old
  `police_job:playerSearched` net event is replaced by the
  `police_job:searchPlayer` callback, which returns
  `{ items = string?, weapons = table? }`, and `searchTimeout` in
  `data/config.lua` sets how long the player has to answer.
- **Impound** deletes the vehicle and fires `police_job:vehicleImpounded`
  (plate, reclaim price, model). Nothing is stored.
- **Impound is refused while a player is sitting in the vehicle**, the officer
  included -- they can be sat in it themselves, and the vehicle vanishing out
  from under them is the thing this stops. NPC occupants do not block a tow.
  Checked on the officer's client for the immediate message and again on the
  server, which is the one that counts: no server native lists a vehicle's
  occupants, so every player's own vehicle is compared against the target.
- **No price dialog.** The officer used to be asked for a reclaim price between
  `minImpoundPrice` and `maxImpoundPrice` before confirming. Impound now goes
  straight to the confirmation, and the price is `defaultImpoundPrice` from
  `data/config.lua`, read on the server. The client no longer sends a price at
  all, so it cannot name its own; `police_job:impoundVehicle` takes the net id
  on its own now. `minImpoundPrice`, `maxImpoundPrice` and the
  `invalid_impound_price`, `impound_reclaim_price` and
  `impound_reclaim_price_description` locale strings went with the dialog.

### Restraints

- **Handcuffs stop the player moving.** Sprint, jump and every movement control
  are disabled for as long as they are cuffed, so a handcuffed suspect has to be
  escorted or put in a vehicle to be moved. **Zipties leave movement alone**, so
  a ziptied player can still walk. In the original both restraints behaved the
  same and both let the player walk off on their own.

### Shot detection

- The original listened for ox_inventory's current-weapon event. This
  version reads the held weapon from ox_lib's cache and maps the weapon
  hash to an ammo type through the new `data/weaponAmmo.lua`.

## Added

- **Duty system.** Duty peds (`data/dutyPeds.lua`) and a `/policeduty`
  command toggle an `onDuty` state bag. The server re-checks the ACE group
  before clocking anyone on, and clocks an officer off automatically if they
  lose the group. Fires `police_job:dutyChanged`.
- **`isOnDuty` exports**, server-side and client-side, so other resources
  can restrict themselves to on-duty police.
- **Jail** (adapted from ND_Jailing). An `ox_target` option on cuffed
  players plus `/jail` and `/unjail` commands, whose allowed groups are set
  in `data/config.lua`. Sentences are stored in a `police_jail` MySQL table,
  re-applied on reconnect and after a resource restart, and an escape zone
  teleports prisoners back. Optional Discord webhook log.
- **Callsigns.** `/callsign` stores a callsign in a `police_callsigns` MySQL
  table. `getCallsign(src)` export for dispatch resources.
- **Officer blips.** On-duty officers see each other on the map, with the
  sprite changing for foot, car, bike and helicopter. Positions are sent
  only to on-duty officers and to holders of the extra state bag keys in
  `data/officerBlips.lua` (`shareWithStates`).
- **GSR results name the subject.** The test result shows the tested
  player's character name and server id, so an officer testing several
  people can tell the notifications apart.
- **Optional integrations.** Duty changes are forwarded to a `hud` resource
  if one exports `setLeoDuty`/`clearDuty`, on-duty police can show a
  companion EMS resource's on-duty blips, and character names are read from
  `characterselector` when it is running (`Bridge.getCharacterName`), with
  the account name as a fallback.
- **oxmysql dependency**, for jail sentences and callsigns.

## Fixes and hardening

- **A player on duty in both jobs got two blips.** `group.management` is in
  `policeGroups` and in `ambulanceGroups`, and `/policeduty` and `/emsduty` are
  independent, so one player can be an on-duty officer and an on-duty medic at
  the same time -- which put them in both position snapshots. Every observer
  then drew one blip from each. The two server threads tick independently, so
  the pair disagreed about where the player was and whether they were in a
  vehicle: on foot the blips sat close enough to pass for one, but driving, a
  stale foot blip trailed the car blip by up to `interval` seconds of travel.
  Both snapshots are now drawn together and anyone in both of them is drawn
  once, as an officer, so such a player has a single blue blip.
- **Both resources drew both snapshots.** `police_job` and `ambulance_job` each
  handle the other's blip event so that cross-visibility works whichever of the
  two the observer is on duty with. For an observer on duty in both, both
  resources drew, doubling every officer and medic blip on their map.
  `ambulance_job` now stands down while `police_job` is running and the
  observer is on police duty, which is exactly when `police_job` draws.
- **A search never found a weapon.** It read `GetCurrentPedWeapon`, which only
  reports the weapon in a ped's hands, and anyone who can be searched has
  already been put to `WEAPON_UNARMED` -- by `disablePlayer` when they are
  cuffed, or by the game when their hands go up -- so every search came back
  "No weapon found". Searches now walk `data/searchWeapons.lua` with
  `HasPedGotWeapon`, which finds holstered weapons too, and report each one
  with its round count. No native dumps a ped's weapons, hence the list; it was
  generated from vMenu's `config/weapons.json` and follows the same convention,
  so a game label key such as `WT_PIST` is shown in the officer's own language
  and an add-on weapon's plain name is shown as written. Keep the two lists in
  step when a weapon is added to the server.
- The weapons are read both from the searched player's own client, which owns
  their ped and can therefore see all of them, and from the officer's, so a
  target who drops or whose client never answers is still searched on whatever
  the officer can see. The two answers are merged.

Problems found in the original code or introduced while porting, and fixed:

- `impoundVehicle` called the notify function without the player id in four
  places, so its error messages never reached the officer.
- The GSR test had no server-side permission check; it was only hidden in
  the UI. It now checks duty status, that the target exists, and distance.
- The cuff check's condition grouping let a player with their hands up be
  cuffed again while already cuffed or mid-cuff.
- "Take out of vehicle" used the wrong seat index for the rear-left seat, so
  the option never appeared for a prisoner sitting there.
- Escort, release, place-in-vehicle and take-out options were shown to
  everyone; they now require being on duty.
- Impound now checks the entity is actually a vehicle.
- Jailing through the `ox_target` option re-checks server-side that the
  target is cuffed and not already jailed, and releases any active escort
  first.
- `/unjail` on a player who is not jailed no longer teleports them.
- Cuff, escort and GSR events validate that the target player exists.

### Escort and cuff desync between the two players

Every one of these was one-sided: each client drove its own half of the action
from data it had locally, so whoever was doing the driving saw a correct result
and the other player did not. Reported as the escorted player walking off in
their own direction on the escorting officer's screen while looking correct on
their own, and the cuffing officer falling through the ground on the suspect's
screen while looking correct on their own.

#### The attachments were only ever applied on one client

This is the cause of both of the symptoms above. `AttachEntityToEntity` only
takes effect on the machine that runs it, and a ped attachment is not part of
what the game syncs about a player ped, so no other client learns about it: they
go on placing that ped from its own position updates, and an attached ped's owner
stops sending meaningful ones, so everybody else dead-reckons it from the last
velocity and animation they saw.

- **Escort**: the suspect attached themselves to the officer, in `setEscorted`.
  Correct for the suspect; on the officer's screen the suspect drifted off in
  whatever direction they were last moving.
- **Aggressive cuff**: the officer attached themselves to the suspect, in
  `agressiveCuffPlayer`. Correct for the officer; on the suspect's screen the
  officer fell through the ground.

`client/attachments.lua` (new) has every client attach its own clones. The
pairing comes from the state bags that already replicate it, read through a
*global* state bag change handler rather than one scoped to the local player:
`isEscorted` on a suspect already held the server id of the officer dragging
them, and `gettingCuffed` now holds the server id of the officer cuffing them
instead of a bare `true` (nothing reads that key for anything but truth, in this
resource or any other on this server). Attachments are re-asserted on a 250 ms
loop as well, for clients that did not have both peds in scope when the state
changed or that stream one in later, and the same loop checks every attachment
against the state bag that justifies it and drops the ones it cannot confirm --
which is how a pair that ended out of scope, or a player who disconnected, gets
cleaned up. `AssertPedAttachment` lets the two owners re-assert their own
attachment every frame, so a ragdoll or a vehicle cannot leave them adrift until
the shared loop comes round.

**Side effect, and a check on the diagnosis**: "Release player" and "Place in
vehicle" both require `IsEntityAttachedToEntity(suspect, officerPed)` on the
*officer's* client, which could never be true while only the suspect's machine
had made the attachment. Both options should have been impossible to see while
escorting someone. They work now.

#### Animation timing

These are smaller and were found while reading the same code; the symptoms above
are explained by the attachments, not by these.

- **The uncuff pair ran a second apart.** `mp_arresting`'s `a_uncuff` (officer)
  and `b_uncuff` (suspect) are two halves of one motion, but `uncuffPed` asked
  the server to uncuff only *after* `a_uncuff` had played its full second and the
  officer's tasks had been cleared. The suspect's half started a second and a
  network hop after the other half had finished. The request is now made first,
  with the dictionary already loaded, and the escort released just before it
  (the server refuses to release anyone who is no longer cuffed).
- **The cuff watchdog held its thread for a whole second.** `disablePlayer` ended
  in a flat `Wait(1000)`, inside the loop that also notices the cuffs coming off,
  so an uncuff landing in that window was acted on up to a second late. The wait
  now ends as soon as `isCuffed` goes false.
- **Both cuff handshakes streamed their animation dictionary after telling the
  suspect**, putting a variable 0-500 ms of streaming between the suspect's pose
  and the officer's, on top of a fixed `Wait(100)` guess at the round trip. Both
  now load before the handshake.
- **The aggressive cuff started its two halves at three different times.** The
  officer's `cop_p2_back_left` went after that `Wait(100)`, and the attachment
  that holds them in the place the animation assumes only after `gettingCuffed`
  had made the full round trip. On the officer's own screen the attachment is
  local and instant, so the pair looked right to them whatever the timing; the
  suspect got the officer's pose at one moment and the officer's position at
  another, so the officer played an arrest at thin air and then snapped into
  place part way through it. The animation and the attachment now happen in the
  same frame, once the suspect has actually struck their half. An officer the
  server refuses now plays no animation at all instead of one that is cut off.
- **Escort animations were chosen from the officer's remote ped.** The suspect's
  client picked `walk`/`run` by reading `IsPedWalking` and `IsPedRunning` on the
  officer's ped. A remote ped's motion state is reconstructed from sync, so it
  lags a hop and flickers between walking and idle while the interpolation
  catches up — and the animation it chose then had to travel back, so the officer
  saw the suspect's legs answer the officer's own movement two hops late: sliding
  along idle, then moonwalking after a stop. An escorting officer now publishes
  their own motion state (`escortMove` on their player state bag, written only
  when it changes), and the suspect reads that, falling back to the old reading
  for the frames before the first value arrives. One hop, no flicker, and the
  same value for every client. The publisher stops itself when the suspect's
  `isEscorted` no longer names this officer, so a refused grab does not leave it
  running.
- **Both escort dictionaries are loaded up front.** Streaming them on the first
  transition stalled the loop exactly when the officer started moving, which
  looked like the suspect being dragged in the wrong animation. The idle branch
  also issued two stop tasks every frame; it now only does so on the transition.

#### Follow-up: the cuff attachment's rotation order was out of range

Reported after the above went in: the escort was fixed, the aggressive cuff was
not. Asked what it looked like, the answer was precise and is what identified
this — *the officer falls through the ground while the animation is playing, and
is fine once it ends*. Attached: broken. Detached: correct. So it was the
attachment itself, not any of the timing.

`client/attachments.lua`'s `cuff` spec passed **20** as `AttachEntityToEntity`'s
14th argument. That argument is the rotation order; 20 is not one. The value
looks like the `-20.0` z-rotation three arguments earlier, duplicated into the
wrong slot. Out of range, the attachment is built from a nonsense rotation, so on
every client that made it the officer sank through the ground for exactly as long
as the attachment lasted. It is **2** now, which is what every other ped-to-ped
attachment on this server passes: the `escort` spec beside it, and the carries in
`hwrp_smallresources` and `ambulance_job`. Nothing else in that call needed
changing — both of those carries pass the same `false, false, false, false`
flags and behave correctly, so `collision`/`isPed`/`fixedRot` were never the
problem.

This also explains why the earlier attachment work looked like it had fixed the
escort and missed the cuff: it had. The escort's parameters were right all along,
and making every client apply the attachment was all the escort needed. The cuff
got the same treatment and still placed the officer with a broken transform.

#### Also corrected in the same pass, none of which caused the above

These were found by reading the cuff path against the escort path before the
symptom was known. They are real, and independent of the rotation order.

The first one restores a claim made earlier in this document that was not
actually true of the cuff:

An escort holds its attachment from `setEscorted`'s `Wait(0)` loop, which calls
`AssertPedAttachment` **every frame** for as long as the escort lasts. The
aggressive cuff called it **once**, straight after `TaskPlayAnim`, and then sat
in a `Wait(100)` poll that never touched the attachment again.

That matters because of which ped is attached. For an escort it is the suspect,
and the suspect's own client runs that per-frame loop. For a cuff the pair is
keyed the other way round — the *officer* is the attached ped — and the officer's
client is the one machine whose re-assert matters, because it is the machine that
resumes sending position updates for that ped the moment the attachment lapses,
which is what every other client then dead-reckons from. So anything that broke
it on the officer's machine (the arrest task itself, a ragdoll, a shove) would
leave the officer adrift until the shared 250 ms loop in
`client/attachments.lua` came round.

`agressiveCuffPlayer` now re-asserts every frame, exactly as the escort does.
This was a latent gap rather than the reported fault: a cuff where nothing
disturbs either ped never needed the repair, which is why the rotation order was
free to be the whole of the visible symptom.

Two more in the same path:

- **The two halves ran for different lengths.** `cop_p2_back_left` was played for
  4000 ms and `crook_p2_back_left` for 4500, with a third literal `4500` in the
  `SetTimeout` that ends the cuff. The officer therefore dropped out of the arrest
  into idle half a second before the suspect stopped struggling, still attached
  behind them, since the attachment only releases when `gettingCuffed` clears —
  that timeout plus a hop. All three now read one `AGGRESSIVE_CUFF_MS`.
- **`DetachEntity(ped)` was called with no flags**, so neither `dynamic` nor
  `collision` was passed. Now `DetachEntity(ped, true, false)`, matching
  `client/attachments.lua`'s own `release` and every other ped detach on this
  server.

**None of this is verified in game**, including the rotation order. It all came
from reading, and confirming it needs two players: one cuffing, one watching from
the suspect's screen, which is the only screen any of it was ever visible on.

#### Still outstanding

What is left of the *timing* is one network hop in each direction, which is
irreducible while each player's own client owns their ped: only the owner's
`TaskPlayAnim` reaches everybody else. For the aggressive cuff that last hop
could be removed with a networked synchronised scene
(`NetworkCreateSynchronisedScene` and friends), which is what `mp_arrest_paired`
is built for and which phase-locks both peds in the engine; that is a rewrite of
the handshake rather than a timing fix. Positionally there is nothing left to
reconcile -- every client computes the attachment itself.

## Known limitations compared with the original

- No evidence system: shots leave no collectable casings or projectiles.
  Only the GSR test records that someone fired.
- No inventory integration at all: no searchable inventories, no item-based
  equipment.
- No impound lot; vehicles are deleted.
- No locker rooms, shotspotter or shield.
- One locale.
