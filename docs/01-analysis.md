# 1. Analysis

What the app must do, whether it can be done, what stands in the way, and which intelligent features
are worth building. Facts were checked on 22 December 2026; sources are at the end. Anything not yet
proven on the real iPad and car is marked **to verify**, with the milestone that settles it.

## 1.1 The goal

A native iPad app that turns an 11" iPad Pro into a cockpit display for the car:

- live vehicle data from an **OBDLink MX+**, grouped so that related values are read together;
- a map that draws the trip as it happens, with **the weather that lies ahead on the route**;
- features that interpret the data, so the driver gets a short conclusion instead of forty numbers;
- open source, buildable and usable by someone else with the same adapter, or with no adapter at all.

The model is the F-35's panoramic display. What makes it good is not the look: it has one large
screen split into *portals*, it merges many sensors into one picture, and it stays quiet until
something matters. Those three ideas drive the design.

## 1.2 Verdict

**Feasible.** Two links must work, and M0 tests both before anything is built on them:

| | Question | Why it matters | Settled in |
|---|---|---|---|
| 1 | Does the MX+ open a data session with our own app? | Without it there is no live data | M0, on the iPad |
| 2 | Can an iPhone feed its position to the iPad over the hotspot? | The author's iPad is **Wi-Fi only**: no GPS and no data connection of its own. Without a position there is no map or weather ahead | M0, in the car |

## 1.3 Feasibility by requirement

| Requirement | Feasible? | Notes |
|---|---|---|
| Read the MX+ over Bluetooth | Yes, one route only | Bluetooth Classic, so Apple's ExternalAccessory framework. See 1.4 |
| Standard engine data | Yes | 37–61 standard requests per pass in the author's logs, depending on the car. See [Vehicle data](05-vehicle-data.md) |
| "Real time" gauges | Yes, for a few at a time | The link is slow. It needs a scheduler that gives speed to what is on screen. See 1.5 |
| Trip plotted on a map | Yes, with an iPhone's help | MapKit; position comes from the iPhone. See 1.6 |
| Weather along the route, at arrival time | Yes | WeatherKit hourly forecast, sampled along the route |
| Rain radar on the map | Yes, with conditions | WeatherKit has no radar images. RainViewer does, for personal and educational use only |
| Official weather warnings | Yes | WeatherKit lists Meteoalarm (the European network) as a source; IPMA's open feed is a direct backup for Portugal |
| Tyre pressure, doors, lights, brake, steering | **Not in the plan** | Not standard OBD data. They need undocumented, per-model requests |
| Current speed limit | **Not from Apple** | MapKit does not provide it. OpenStreetMap could; kept as a later idea |
| Turn-by-turn navigation | **Out of scope** | Apple Maps and Waze do it better. We use the route for weather and fuel |
| Works without internet | Partly | All car data, recording and alerts do. Map tiles and weather need a connection, so the last forecast is kept and shown with its age |

## 1.4 The adapter connection (main risk)

**The MX+ uses Bluetooth 3.0 Classic, not Bluetooth Low Energy.** OBDLink's comparison table says so
(the LE model is the OBDLink **CX**). On iPadOS this rules out CoreBluetooth, which most OBD tutorials
and open-source Swift libraries use. The route is Apple's **ExternalAccessory** framework, which works
with certified (MFi) accessories such as the MX+.

What follows from that:

1. **Protocol name.** The app must list the adapter's protocol string in `Info.plist`. Public projects use
   `com.obdlink`, but OBDLink does not publish it and no source found shows it working end to end.
   **To verify in M0**: the app declares `com.obdlink`, lists what the connected adapter reports, and
   tries to open a session. If that fails, the next step is to ask OBDLink support.
2. **Building it yourself works; the App Store is a separate matter.** Apple states that the
   *manufacturer* decides which third-party apps may use an accessory. App Store release needs OBD
   Solutions to approve the app under its MFi product plan. At least one independent app lists such an
   approval, so it's possible. Installing from Xcode is expected not to need it (**to verify in M0**).
   **Decision: distribute as source code, built with Xcode.** App Store or TestFlight is an optional
   later step.
3. **No Simulator.** The iOS Simulator cannot reach the adapter. Everything except the connection itself
   must therefore run against a **simulated car** and **replayed recordings**. This is also what lets
   people without an adapter try the app.
4. **One app at a time** is the safe assumption: close the OBDLink app before using this one.

If M0 fails and OBDLink cannot help, the fallback is an OBDLink CX (Bluetooth LE). The connection sits
behind an interface, so the rest of the app would not change.

## 1.5 How fast the data really is

This matters most for how the app *feels*. From nine drives logged on the author's cars with the MX+
and OBDLink's own app:

| Car | Requests per pass | Time between two RPM readings (median) | Requests per second |
|---|---|---|---|
| CX-5 (petrol, mild hybrid) | 61 | 3.4–3.8 s | 16–18 |
| CX-60 (diesel, mild hybrid) | 38–57 | 1.2–2.4 s | 20–35 |
| MX-5 (petrol) | 37 | 1.2–1.3 s | 29–31 |

Asking for everything in turn gives a rev counter that moves once every 1–4 seconds. The *total* rate is
workable; the *order* is the problem. So:

- **A priority scheduler.** Fast signals (RPM, speed, pedal, load) are asked many times per second,
  temperatures every few seconds, constants once. Opening a page raises the priority of its signals.
- **Several values per request.** On CAN cars one request can carry up to six standard PIDs. This is the
  largest expected gain. **To verify in M1**, per car.
- **Honest smoothing.** Needles glide between real readings at the display's frame rate but never past the
  last one. A value that stops arriving is greyed out with its age, never frozen as if live.

**Target: RPM and speed at 5 Hz or more** with a full page open, 10 Hz if multi-value requests work.
These figures reflect one app's behaviour, so they are a floor to improve on, not a limit of the adapter.

## 1.6 The iPad in a car

| Topic | Finding | Consequence |
|---|---|---|
| **GPS** | Only Wi-Fi + Cellular iPads have it; the author's is Wi-Fi only | The iPhone supplies the position. See below |
| **Internet** | Same split | The iPhone's Personal Hotspot, for map and weather |
| **Heat** | Rated for 0–35 °C in use. Apple warns about direct sun, GPS use in cars and charging | The app lowers its frame rate and pauses 3D as the iPad warms. Mount in the shade, near an air vent. Never leave it in a parked car in summer |
| **Sunlight** | 1000 nits full screen | Good, but dark themes wash out in direct sun, so there is a day theme too |
| **Power** | Bright screen + GPS + Bluetooth | Plan on a USB-C car charger of 30 W or more |
| **Sensors** | Gyroscope, accelerometer and barometer | G-meter and road gradient without the car's help |

### Position for a Wi-Fi iPad

Joining an iPhone's hotspot does **not** give the iPad its GPS, according to most reports; at best the iPad gets a
rough position from Wi-Fi networks. The options:

| Option | For | Against |
|---|---|---|
| **Companion app on the iPhone** (chosen) | Nothing to buy; the iPhone is already there for the hotspot; good GPS | A second small app to build and install; both devices must be on the same network |
| **Bluetooth GPS receiver** (alternative) | Users report that a Garmin GLO 2 feeds a Wi-Fi iPad directly; no code needed; 10 positions per second according to a retailer | One more device to buy and charge; not officially documented by Apple or Garmin |
| **Position-sharing app from the App Store** | Exists | Third party sees your position; may not feed other apps |
| **Car data only** | Always available | Gives distance, not place: no map |

The companion, **Canopy Link**, sends position, course, speed and accuracy once per second over the local network.
It needs no internet for that, runs with the iPhone locked, and only talks to an iPad it was paired with. The author's
IDA project already has an iPhone-to-iPad link of this kind, so its approach can be reused.

The app takes the best source available: the iPad's own (cellular model or Bluetooth receiver) or the iPhone's.
In short gaps such as tunnels it carries on along the route using the car's speed, marked as estimated. **With no
position at all, everything except the map and weather ahead still works.**

## 1.7 Safety and the law

A screen this size can be a hazard. These are requirements, not advice:

1. **Readable at a glance.** The primary page answers "is everything fine?" without reading a number.
2. **One touch, big targets.** Moving between pages takes one tap on a target of at least 76 pt. No typing,
   scrolling lists or settings while moving.
3. **The app comes to the driver.** It changes page by itself when asked to, and speaks what matters.
4. **Quiet by default.** Every alert must persist before it fires, and has a cooldown.
5. **Read-only towards the car.** The app never writes to the car. It has no code clearing, no coding and
   no actuator tests; the command layer only accepts an allow-list of read requests.
6. **Advisory only.** It does not replace the car's instruments, and says so at first start.

In Portugal, article 84 of the *Código da Estrada* forbids continued handling of devices that can impair
driving; press reports give fines of €250–€1,250 and three points. **Nothing found says clearly how it applies to a
mounted tablet.** Check the current text or ask ANSR before relying on it, and mount the iPad so that it
does not block the view, the controls or an airbag. Other countries differ.

## 1.8 Weather, maps and what they cost

| Source | Used for | Key or cost | Limits |
|---|---|---|---|
| **WeatherKit** (default) | Hourly forecast along the route, next-hour rain where available, warnings | Included in the paid Apple Developer Program: 500,000 calls/month | Attribution is mandatory. Next-hour rain isn't available everywhere (**to verify for Portugal in M5**) |
| **Open-Meteo** (alternative) | The same forecast for people without a paid account; terrain height along the route | No key | Non-commercial use, 10,000 calls/day, attribution |
| **IPMA** | Official Portuguese warnings, if Meteoalarm data is missing | No key | Portugal only |
| **RainViewer** | Radar images over the map | No key | Personal and educational use, attribution, no uptime promise |
| **MapKit** | Map, route, fuel stations | None | Needs a connection |

A 300 km trip sampled every 25 km and refreshed every 15 minutes is about 150 calls, so the quota is not
a concern.

Free Apple accounts can't use WeatherKit, and apps they install expire after 7 days. The build must
therefore work with Open-Meteo alone, or most people who clone the repository couldn't run it.

**Privacy.** Weather and route requests necessarily send positions to those services. Apart from the
iPhone-to-iPad link, which stays on the local network, nothing else leaves the devices: no account, no analytics, no server of ours. The VIN is never sent or logged in plain text.

## 1.9 Intelligent features: what I propose

Ranked by value to the driver against the risk of being wrong. "Rules" means plain, testable logic;
"learned" means statistics on the car's own past drives, computed on the iPad.

| # | Feature | What the driver gets | How | Milestone |
|---|---|---|---|---|
| 1 | **Master Caution** | One light and one sentence when something is wrong, ordered by urgency | Rules with persistence and cooldown | M6 |
| 2 | **Weather threat timeline** | "Heavy rain in 34 km, about 18 minutes, lasts 25 km" | Forecast at each route point *for the time you get there* | M5 |
| 3 | **Bingo fuel** | Whether you arrive with your reserve, and the last sensible place to refuel | Tank level + consumption learned for this car, corrected for wind, gradient and temperature | M7 |
| 4 | **Wind, glare and ice cues** | Crosswind on exposed stretches, low sun ahead, "3 °C and wet: possible ice" | Geometry: wind, sun and heading; temperature and humidity rules | M5 |
| 5 | **Phase of flight** | The right page at the right moment: checks at start, engine during warm-up, map when cruising | State machine on engine, speed and distance to go. Can be turned off | M6 |
| 6 | **Diesel guardian** (CX-60) | "Filter regeneration running: keep driving about 10 min"; AdBlue level and range | The car reports regeneration status, filter pressure and tank level | M6 |
| 7 | **"Not like your car"** | "Coolant is 7 °C above normal for this load and temperature", before any warning lamp | Learned baseline per operating condition. Robust statistics, not a black box | M8 |
| 8 | **Voice copilot** | Spoken briefing before departure, short callouts on the way, debrief on arrival | Facts computed by the app, wording by Apple's on-device model, fixed templates as fallback | M6 (callouts), M8 |
| 9 | **Trip debrief** | What the trip cost, where the fuel went, how it compares with the same route before | Recorded trips | M8 |
| 10 | **Rest reminder** | A nudge after two hours, with a stop near the route | Timer + map search | M7 |

Three rules for all of them:

- **The language model never produces a number, a diagnosis or an alert.** It only rephrases facts already
  computed. If it is unavailable or doesn't support the language, a template says the same thing.
- **Every conclusion shows what it rests on**: tap it to see the values and the comparison.
- **Learned features stay silent until they have enough drives**, and say so.

**Considered and rejected:** predicting component failure (no data to train or test it on), drowsiness
detection (no reliable signal here), a driver score (invites gaming, helps nobody), a cloud chatbot
(needs a connection, a key and the driver's attention).

## 1.10 Main decisions

| Topic | Choice | Why |
|---|---|---|
| Platform | iPadOS 27, native SwiftUI, landscape first | Matches the installed Xcode 27.3 and the M5 iPad |
| Adapter link | ExternalAccessory behind an interface | Only route for the MX+; leaves room for LE adapters |
| Logic | Swift package, separate from the app | Tested on the Mac in seconds, without iPad or Simulator |
| Storage | SQLite through GRDB | Thousands of readings per minute, crash-safe, easy to export |
| Weather | WeatherKit, or Open-Meteo at build time | Quality for the owner, access for everyone else |
| Dependencies | GRDB only | Less to break and to audit |
| Position | iPhone companion app; Bluetooth GPS or a cellular iPad also work | The iPad has no GPS, and the iPhone is needed for internet anyway |
| Distribution | Source on GitHub, MIT licence | The App Store depends on a third party's approval |
| Working name | **Canopy** | The clear cover over a cockpit. Set in one configuration file, easy to change |

## 1.11 Risks

| Risk | Impact | Response |
|---|---|---|
| The MX+ refuses our app | No live data | First task of the project (M0); ask OBDLink; fall back to the LE model |
| Polling too slow | Sluggish gauges | Scheduler, multi-value requests, fewer signals per page; measured in M1 |
| iPhone link fails or drops | No map, no weather ahead | Tested in M0; automatic reconnection; car speed bridges short gaps; Bluetooth GPS as plan B |
| Overheating in summer | Dimming, shutdown | Heat-aware rendering, mount advice, one-hour soak test (M9) |
| False alerts | Driver ignores everything | Persistence, cooldown, tests against recorded drives |
| Draining the car battery | Car won't start | The MX+ sleeps by itself; the app stops polling when the engine is off. Checked in M9 |
| Radar source changes its terms | No radar | Optional layer; the forecast timeline doesn't depend on it |
| Private data in a public repository | VIN or home address leaked | Synthetic samples only, automatic check before each release |

## 1.12 Sources

- OBDLink: [adapter comparison](https://support.obdlink.com/support/solutions/articles/43000713351),
  [MX+ product page](https://www.obdlink.com/products/obdlink-mxp/),
  [programming manual (PDF)](https://www.scantool.net/scantool/downloads/678/obdlink_frpm_e.pdf)
- Apple: [ExternalAccessory](https://developer.apple.com/documentation/externalaccessory),
  [iPad Pro specifications](https://www.apple.com/ipad-pro/specs/),
  [operating temperatures](https://support.apple.com/en-us/118431),
  [WeatherKit](https://developer.apple.com/weatherkit/) and its
  [data sources](https://developer.apple.com/weatherkit/data-source-attribution/)
- Protocol string in public projects: [ecutweaker-ios](https://github.com/amp3rrr/ecutweaker-ios),
  [get-ride](https://github.com/getgroupmy/get-ride/pull/117) (neither confirms it with an MX+).
  Independent app with an MFi approval number: [r53obd](https://apps.apple.com/us/app/id6780740904)
- Position on Wi-Fi iPads, user reports only: [hotspot](https://discussions.apple.com/thread/252033072),
  [Bluetooth receivers](https://discussions.apple.com/thread/256209627),
  [GLO 2 at a retailer](https://www.aircraftspruce.com/catalog/pnpages/11-16754.php)
- Weather: [Open-Meteo terms](https://open-meteo.com/en/pricing),
  [its elevation data](https://open-meteo.com/en/docs/elevation-api),
  [RainViewer API](https://www.rainviewer.com/api.html), [IPMA open data](https://api.ipma.pt/)
- Portuguese law, press only: [e-konomista](https://www.e-konomista.pt/alta-voz-telemovel-conducao-proibido/),
  [Pplware](https://pplware.sapo.pt/informacao/multa-ao-telemovel-e-melhor-evitar-pois-e-grave-e-pesada/)
