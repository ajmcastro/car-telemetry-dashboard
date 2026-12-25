# 4. Roadmap

**Milestones start only when the owner says so** (for example "Start M0"). Each ends with something that
runs and can be tried, then a short review before the next.

**Status on 25 December 2026: M0 and M1 are tested in the cars. M2 to M10 are built** (the owner asked for M1 to M10 in one go)
**and tested on the Mac and in the Simulator only.** Everything marked 🚗 waits for the [cockpit car test](08-cockpit-car-test.md).
One M1 point failed: the adapter hung in the CX-60 ([what is known](05-vehicle-data.md#when-the-adapter-stalls)).

Size compares milestones with each other: S small, M medium, L large.
🚗 marks work that needs the iPad and the car. ⬜ not started, 🔶 built, with open points, ✅ done.

| | Milestone | What you can do at the end | Size | |
|---|---|---|---|---|
| ✅ | [M0](#m0--first-contact) First contact | See your car's RPM in our own app | S | 🚗 |
| 🔶 | [M1](#m1--data-engine) Data engine | Every value your car offers, as fast as the link allows; a simulated car | L | 🚗 |
| 🔶 | [M2](#m2--cockpit) Cockpit | The FLY page, themes, rail and instruments | L | 🚗 |
| 🔶 | [M3](#m3--system-pages) System pages | ENG, SYS and FUEL, adapted to each car | M | 🚗 |
| 🔶 | [M4](#m4--map-and-trips) Map and trips | The drive drawn live on the map, with the iPhone as GPS; trips saved, replayed, exported | L | 🚗 |
| 🔶 | [M5](#m5--weather-ahead) Weather ahead | The weather you will meet, where and when | L | 🚗 |
| 🔶 | [M6](#m6--alerts-and-voice) Alerts and voice | Master Caution, spoken callouts, trouble codes, automatic pages | M | 🚗 |
| 🔶 | [M7](#m7--fuel-and-range) Fuel and range | Arrive-with-reserve prediction, fuel stops, rest reminder | M | 🚗 |
| 🔶 | [M8](#m8--learning-and-copilot) Learning and copilot | "Not like your car", briefing and debrief | L | 🚗 |
| 🔶 | [M9](#m9--hardening) Hardening | A long summer drive without surprises | M | 🚗 |
| 🔶 | [M10](#m10--public-release) Public release | A stranger can build and use it from the README | M | |

```mermaid
flowchart LR
    M0 --> M1 --> M2 --> M3 --> M6
    M2 --> M4 --> M5 --> M6
    M5 --> M7
    M3 --> M7
    M6 --> M8
    M7 --> M8 --> M9 --> M10
```

**M0 to M5 deliver what was asked for**: live dashboard, map, weather. M6 to M8 add the intelligence. M9 and M10
make it dependable and public. The order can change after M2.

Every milestone also keeps these true: tests pass, the documents match the app, the simulated car can
show the new feature, and no private data enters the repository.

---

## M0 — First contact

**Goal:** settle the two main risks, adapter and position, before building anything on top of it.

1. Xcode project, signing through a local file that is never committed, app on the iPad.
2. Declare the adapter's protocol, list connected accessories, open a session.
3. A plain screen: connection state, raw text sent and received, RPM and speed.
4. A bare iPhone app that sends its position to the iPad over the iPhone's hotspot, with the iPhone locked.
5. Note what happens on engine off and on, unplugging, and with another app in front.

**Done when**
- 🚗 RPM and speed from the CX-5 appear in our app and match the car's dials.
- 🚗 The iPhone's position arrives on the iPad about once per second for a 15-minute drive, while the MX+ is connected
  and the iPad has internet through the hotspot.
- The protocol string, the adapter's identification and the behaviour in step 5 are written in
  [Vehicle data](05-vehicle-data.md).

**State on 22 December 2026**
- Built: adapter commands with the read-only allow-list, session with recovery, simulated adapter, position link, event
  log, and one plain screen per app. Tested on the Mac, and the two apps together in the Simulator.
- Car test done: 28 minutes of live values without a break, position once per second, internet throughout.
- Found and fixed: the adapter stalled once, and the app blamed the ignition and waited. It now reconnects.
- The owner confirmed that RPM matched the dial and that the iPhone was locked during the drive, so every "done when"
  point above is met.
- Closed by the M1 car test: hotspot off and on works, and the new session after a stall helped once in two cases.
- Left for later on purpose: pairing and encryption of the position link (M4), Portuguese (M2). Until M4, use Canopy Link
  only on your own hotspot or home network: it sends to any iPad running Canopy there.

**Decision:** *go* if the session opens. If not: ask OBDLink support, and choose between waiting and an
LE adapter. If the iPhone link fails, plan B is a Bluetooth GPS receiver. M1 to M5 can proceed on the simulated car meanwhile, but that is a decision to take, not a default.

---

## M1 — Data engine

**Goal:** all the car's data, reliably, at the best rate the link allows.

1. `OBDKit`: command layer with the read-only allow-list, decoding of all PIDs in [Vehicle data](05-vehicle-data.md).
2. Find what the car supports; VIN to profile; profiles for CX-5, CX-60 and MX-5.
3. Scheduler with groups, several values per request, and measured rates.
4. Recovery from drops, silence, engine off and garbage.
5. Simulated cars: petrol, diesel mild hybrid, small roadster; with faults on demand.
6. Telemetry hub with units, age and quality; computed values.
7. Automatic build and tests on each push.

**Done when**
- Every PID formula is tested against known answers; conversation tests cover the failures in step 4.
- A test proves that no command that writes to the car can be sent.
- 🚗 RPM and speed at **5 Hz or more** on each car, held for 30 minutes. If a car can't, the reason and the
  achieved rate are written down.
- 🚗 Data returns within 15 s of restarting the engine, with no touch.

**State on 22 December 2026**
- Built and tested on the Mac: 72 number formats with known answers, shared requests, scheduler, recovery, hub, computed
  values, three profiles, three simulated cars with faults on demand. The formulas' steps also fit every value of 47
  kinds in the author's own logs from the three cars.
- In the Simulator each car is recognised and all its signals arrive. After a simulated adapter stall, values
  returned by themselves in 13 s.
- All checks pass on GitHub: tests, both app builds and the private-data scan. A run marked as failed with no steps only
  means that GitHub had no Mac free; run it again.

**Car test on 25 December 2026** ([results](07-m1-car-test.md#results-25-december-2026))
- Met: data back 6 s after an engine restart at most; 5 Hz or more held for 30 minutes in the CX-5 and MX-5.
- **Not met: 30 minutes in the CX-60.** The rate was fine (7 Hz), but the adapter hung after 20 minutes and only unplugging
  helped. The cause is not known: the firmware was current (5.13.1). Next step: repeat
  the drive, and if it hangs again, drive once with OBDLink's own app to compare.

---

## M2 — Cockpit

**Goal:** the look and feel, on the page that matters most.

1. Instruments: dial, range bar, trend line, G-meter, number with age.
2. Frame: status strip, portals and swapping, rail on either side, timeline placeholder.
3. FLY page from live data; night, dimmed and day themes; English and Portuguese; units.
4. Smooth needles that never overshoot; frame rate that follows heat.
5. Demo mode with the simulated car, from the first screen.
6. First-start notice and the driving lock.

**Done when**
- The FLY page works in all themes with all three simulated cars, with nothing cut off or empty.
- 🚗 Readable from the driver's seat at night and in direct sun; sizes adjusted and written down.
- Drawing stays at 60 frames per second or more on the iPad while recording is simulated.

**State on 25 December 2026**
- Built. In the Simulator the page is complete with all three cars, in all themes, in both languages and in portrait.
- The gear stands between RPM and power, after the owner's feedback. The rail is on the left.
- Old values turn grey with their age, also when the car goes silent altogether.
- **Open:** 🚗 readability and sizes. Frame rate: written for up to 120 per second, not measured on the iPad.

---

## M3 — System pages

**Goal:** the metrics grouped by how they relate.

1. ENG: the chain from pedal to torque.
2. SYS: heat, electrics, exhaust treatment.
3. FUEL: consumption, tank, simple range, cost from a price you enter.
4. Pages rearrange to what the car supports.
5. Sub-portals for every group.

**Done when**
- No page shows an empty gauge on any of the three cars.
- 🚗 On the CX-60, regeneration and AdBlue values agree with the OBDLink app.

**State on 25 December 2026**
- Built. Pages show only what the car answers; each group can also fill the large portal on DRIVE.
- **Open:** 🚗 regeneration and AdBlue against the OBDLink app.

---

## M4 — Map and trips

**Goal:** the trip on the map, and kept.

1. Canopy Link for iPhone: pairing, automatic start and reconnection, position while locked. The iPad's own position is
   used when it has one.
2. NAV page: live track, coloured by speed, consumption or altitude; follow modes.
3. Recorder; automatic trip start and end; a trip survives a crash.
4. LOG page: trip list, summary, replay with the instruments moving.
5. CSV and GPX export with the ends of the route hidden.
6. Destination search and route.

**Done when**
- 🚗 A drive of an hour is recorded without gaps, distance within 2 % of the car's trip meter.
- Killing the app mid-drive loses at most one second and the trip continues.
- 🚗 With the iPhone locked, the link recovers by itself after the hotspot drops, and a tunnel shows as an estimated stretch.
- An iPad that isn't paired receives nothing.

**State on 25 December 2026**
- Built. In tests a killed app continues its trip, and an iPhone with another code gets nothing. The two apps were paired in
  two Simulators: wrong code refused and explained on both sides, then the right one, position once per second.
- Values are stored once per second; live instruments use the full rate.
- **Open:** 🚗 distance against the trip meter, one hour without gaps, tunnel, hotspot drop with the locked iPhone.

---

## M5 — Weather ahead

**Goal:** what you will drive into, and when.

1. WeatherKit and Open-Meteo behind one interface, with attribution.
2. Route sampled by distance; forecast for the *arrival time* at each point, corrected by actual progress.
3. Threats: rain, snow, fog, wind across the road, heat, possible ice, low sun ahead.
4. Weather timeline on every page; route colouring and tags on NAV.
5. Official warnings; radar layer, off unless enabled.
6. No connection: last forecast, with its age.

**Done when**
- Tests with made-up forecasts prove threats land at the right place and time, and that sun and crosswind
  geometry is right.
- A build without a paid Apple account shows the same screens through Open-Meteo.
- 🚗 On three trips with changing weather, what was announced is compared with what was met, and written down.
- Next-hour rain and warnings are confirmed available or not for Portugal.

**State on 25 December 2026**
- Built with Open-Meteo, official warnings from IPMA (Portugal) and radar from RainViewer (off by default).
- **WeatherKit is not built.** It needs a paid Apple account and a change to it. The interface is ready for it.
- Confirmed: Open-Meteo and IPMA answer for Portugal. Open-Meteo's rain is hourly here; next-hour rain by the minute is not used.
- **Open:** 🚗 announced against met weather on three trips.

---

## M6 — Alerts and voice

**Goal:** the app speaks up when it should, and only then.

1. Alert engine with levels, persistence, cooldown and acknowledgement.
2. Rules for temperature, voltage, fuel, weather, diesel system and lost data.
3. Voice in English and Portuguese, lowering music while it speaks; mute in one tap.
4. Trouble codes: read and explain stored, pending and permanent codes.
5. Phase of flight and automatic pages.
6. `canopy-replay`: run the rules over recorded drives from the Mac.

**Done when**
- Every rule has a test where it fires and one where it must not.
- Across all recorded normal drives: **no false warnings**, and at most one false caution per hour.
- 🚗 Voice is clear over road noise and through the car's speakers.

**State on 25 December 2026**
- Built. Each of the 23 alerts has a test where it fires and one where it must not.
- Over the 9 older recorded drives (7.3 hours, three cars): no warning, one caution, which was right (2 hours without a break).
- **Open:** 🚗 voice in the car; trouble codes from a real car, so far only simulated.

---

## M7 — Fuel and range

**Goal:** a range you can trust.

1. Consumption model per car, learned from recorded trips: speed, gradient, wind, temperature.
2. Terrain height along the route.
3. Fuel on arrival with a margin; "last sensible fuel stop"; reserve set by the driver.
4. Rest reminder with a stop near the route.

**Done when**
- On recorded trips not used for learning, predicted fuel is within **10 %** for trips over 50 km, and beats
  the simple average. If the detailed model isn't better, the simple one ships.
- 🚗 The low-reserve caution appears early enough to act on.

**State on 25 December 2026**
- Built: a physical model per car (weight, drag, climb, wind, temperature) that corrects itself with each trip.
- Before any learning it was 14 % off on the only recorded trip over 50 km (294 km: 15.1 L estimated, 17.2 L used).
- **Open: the 10 % goal can't be proven yet**, and neither can that the model beats the simple average. That needs more long trips
  than have been recorded. Until 3 trips are learned the app says *rough estimate*.

---

## M8 — Learning and copilot

**Goal:** the app knows this car.

1. Baselines per operating condition; "not like your car" with the comparison shown.
2. Spoken briefing before leaving: route, weather, fuel, car state.
3. Trip debrief and comparison with earlier trips on the same route.
4. Wording by Apple's on-device model when available, templates when not.

**Done when**
- Faults injected in recorded drives (slow overheating, weak charging, drifting fuel trim) are caught, with no
  alert on the untouched drives.
- A test checks that every number in a generated text exists in the facts given to it; otherwise the
  template is used.
- Below the minimum number of drives, the feature says it is still learning.

**State on 25 December 2026**
- Built. The language model only rewords; a test proves that text with other numbers is thrown away.
- Faults put into 25-minute parts of the CX-60's older drives, each compared with the other parts: coolant slowly 12 °C higher was noticed in
  5 of 8, charging 1.2 V lower in 6 of 8, and nothing was raised on the 8 untouched parts. The misses were parts too short or
  too different to have five others to compare with.
- **Open:** fuel trim, oil and filter pressure, because the recorded drives hold too few values of them. More drives will show.

---

## M9 — Hardening

**Goal:** trust it on a long trip.

1. Two-hour soak on the simulated car: memory, storage, heat.
2. Heat and battery measured in the car, with the charger that will be used.
3. Rare paths: phone calls, split screen, iPad locked, low storage, time zone change.
4. Accessibility: text sizes, colour-blind check, VoiceOver when parked.
5. The car's battery over a week with the adapter left in.

**Done when**
- 🚗 A drive of two hours or more with no crash, no manual reconnection and no gap over 15 s.
- 🚗 One hour in warm weather without the iPad shutting down; what the app reduced, and when, is written down.

**State on 25 December 2026**
- Two hours on the simulated diesel in the Simulator: no crash, one connection held throughout, longest RPM gap 0.4 s. Memory rose from 240 to 335 MB in the first 25 minutes, peaked at 353 MB and ended at 338 MB. Processor use was steady at about 25 % of one core. The demo database, which also holds earlier test trips, was 4.9 MB. Heat can't be measured in the Simulator.
- A killed app, a hung adapter and a full disk are handled; the first two were tried in the Simulator.
- VoiceOver reads the instruments; the track's colours also differ for people who confuse red and green.
- **Open:** all 🚗 points, a two-hour run and heat on the real iPad, phone calls, split screen, battery over a week.

---

## M10 — Public release

**Goal:** someone else can use it without asking.

1. User guide with real screenshots: mounting, pairing, first drive, each page, troubleshooting.
2. Build guide tested from a clean clone, with a free and with a paid Apple account.
3. How to contribute a car profile, with a form for reporting a car.
4. Privacy check over all files and the whole git history: VIN, positions, team ID, email.
5. Issue templates, changelog, version 1.0 tag, synthetic sample drive.

**Done when**
- From a fresh clone, following only the README, the demo runs in the Simulator and the app installs on an iPad
  (and Canopy Link on an iPhone).
- The privacy check passes.
- The owner publishes the repository.

**State on 25 December 2026**
- Written: [user guide](09-user-guide.md), [building](10-building.md), form for reporting a car, issue templates, changelog,
  synthetic sample drive. The repository is already public.
- Both apps build for the Simulator from a clean copy without the signing file. Canopy is installed on the owner's iPad.
- **Open:** a free Apple account was not tried. No 1.0: the version is 0.9 until the car test has passed.

---

## Later, if wanted

- OBDLink CX and other Bluetooth LE adapters: the change that would help other users most.
- iPhone as a second display; IDA as a position source, so that only one app runs on the iPhone.
- Speed limits from OpenStreetMap.
- Manufacturer data (tyre pressure, wheel speeds), read-only, per model.
- Fuel prices at stations.
- Offline maps.
- App Store release, if OBD Solutions approves the app.
