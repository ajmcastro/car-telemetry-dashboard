# 4. Roadmap

**Milestones start only when the owner says so** (for example "Start M0"). Each ends with something that
runs and can be tried, then a short review before the next.

**Status: M1 built, its [car test](07-m1-car-test.md) is open. M0: decision *go*.** The [car test](06-m0-car-test.md) settled both main risks: the MX+ talks to our app,
and the iPhone's position reaches the iPad. Open points are listed under M0.

Size compares milestones with each other: S small, M medium, L large.
🚗 marks work that needs the iPad and the car. ⬜ not started, 🔶 in progress, ✅ done.

| | Milestone | What you can do at the end | Size | |
|---|---|---|---|---|
| 🔶 | [M0](#m0--first-contact) First contact | See your car's RPM in our own app | S | 🚗 |
| 🔶 | [M1](#m1--data-engine) Data engine | Every value your car offers, as fast as the link allows; a simulated car | L | 🚗 |
| ⬜ | [M2](#m2--cockpit) Cockpit | The FLY page, themes, rail and instruments | L | 🚗 |
| ⬜ | [M3](#m3--system-pages) System pages | ENG, SYS and FUEL, adapted to each car | M | 🚗 |
| ⬜ | [M4](#m4--map-and-trips) Map and trips | The drive drawn live on the map, with the iPhone as GPS; trips saved, replayed, exported | L | 🚗 |
| ⬜ | [M5](#m5--weather-ahead) Weather ahead | The weather you will meet, where and when | L | 🚗 |
| ⬜ | [M6](#m6--alerts-and-voice) Alerts and voice | Master Caution, spoken callouts, trouble codes, automatic pages | M | 🚗 |
| ⬜ | [M7](#m7--fuel-and-range) Fuel and range | Arrive-with-reserve prediction, fuel stops, rest reminder | M | 🚗 |
| ⬜ | [M8](#m8--learning-and-copilot) Learning and copilot | "Not like your car", briefing and debrief | L | 🚗 |
| ⬜ | [M9](#m9--hardening) Hardening | A long summer drive without surprises | M | 🚗 |
| ⬜ | [M10](#m10--public-release) Public release | A stranger can build and use it from the README | M | |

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
- **Open before closing M0:** a drive with the stall fix, and hotspot off and on. Both are part of the M1 car test.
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
- On GitHub the tests, the private-data scan and the Canopy Link build pass. The Canopy build has not run there yet:
  GitHub had no Mac free for it.
- **Open:** both 🚗 points, in all three cars. Redlines for the profiles.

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

---

## Later, if wanted

- OBDLink CX and other Bluetooth LE adapters: the change that would help other users most.
- iPhone as a second display; IDA as a position source, so that only one app runs on the iPhone.
- Speed limits from OpenStreetMap.
- Manufacturer data (tyre pressure, wheel speeds), read-only, per model.
- Fuel prices at stations.
- Offline maps.
- App Store release, if OBD Solutions approves the app.
