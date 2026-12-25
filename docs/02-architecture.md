# 2. Architecture

## 2.1 The shape of it

```mermaid
flowchart LR
    subgraph Sources
        MX["OBDLink MX+<br/>ExternalAccessory"]
        SIM["Simulated car"]
        REP["Recorded drive"]
        LOC["iPad motion,<br/>barometer"]
        PHONE["Position: iPhone,<br/>or iPad if it has GPS"]
        WX["Open-Meteo, IPMA"]
    end
    MX --> OBD["OBD session<br/>commands, decoding,<br/>scheduler"]
    SIM --> OBD
    OBD --> HUB["Telemetry hub<br/>latest value + age<br/>of every signal"]
    REP --> HUB
    LOC --> HUB
    PHONE --> HUB
    WX --> ROUTE["Route weather"]
    HUB --> DER["Derived values"]
    DER --> HUB
    HUB --> INT["Alerts, fuel,<br/>phase, baselines"]
    ROUTE --> INT
    HUB --> REC["Recorder<br/>SQLite"]
    HUB --> UI["Cockpit pages"]
    ROUTE --> UI
    INT --> UI
    INT --> VOICE["Voice"]
```

Three rules hold it together:

1. **One hub.** Every value, whatever its source, becomes a *signal* with a unit, a time and a quality
   (live, estimated, stale). Pages and alerts read signals; they never know about PIDs or Bluetooth.
2. **The source is replaceable.** The simulated car answers the *same text commands* as the real adapter, so
   it exercises the same code. A recorded drive replays signals at real or higher speed.
3. **Logic without UI.** Everything that decides something lives in a package tested on the Mac.

## 2.2 Repository layout

```
App/                          # thin SwiftUI app
  Canopy.xcodeproj
  Canopy/                     # Cockpit.swift joins the parts once per second; pages, instruments, map
  CanopyLink/                 # small iPhone app: sends its position to the iPad
  Config/                     # Base.xcconfig, Info.plist, Signing.local.xcconfig.example
Packages/CockpitKit/          # all logic; builds for iPadOS and macOS
  Sources/
    OBDKit/                   # commands, session, decoding, scheduler, trouble codes. No dependencies
    OBDSimulator/             # simulated cars that answer adapter commands
    Telemetry/                # signals, hub, computed values, car profiles (JSON), event log
    PositionLink/             # iPhone-to-iPad messages, pairing, choice of source
    Geo/                      # distances, routes, position of the sun
    Trips/                    # recording, storage, export
    RouteWeather/             # route sampling, forecast providers, threats, glare, wind
    Intelligence/             # alerts, fuel, phase, baselines, wording
    canopy-replay/            # Mac command-line tool: replay a drive, list its alerts
  Tests/
Samples/                      # synthetic drives only
docs/
scripts/                      # private-data check
.github/workflows/            # build, tests, private-data check
```

`OBDKit` depends on nothing else here, so another app can use it by itself.

## 2.3 Main parts

**`AdapterLink`** is the interface to the hardware: open, close, write bytes, receive bytes, state changes.
The ExternalAccessory version is the only code that knows about the MX+. It lives in the app because it
needs a real device.

**`OBDSession`** (an actor) owns the conversation: one command at a time, timeouts, recovery. Its states are
`opening → identifying → live`, plus `waitingForCar` when the adapter answers and the car doesn't, and `ended`. The
app opens a new session 2 s after one ends, and less often if several fail in a row (`RetryLadder`). While the ignition is off it asks every 2 s for a minute, then every
10 s, to let a parked car sleep. If the adapter itself is silent, it ends the session so that a new one can help.

**Position** comes from Canopy Link on the iPhone, or from the iPad's own GPS if it has one. The link finds the
iPad with Bonjour and sends small messages over an encrypted connection (TLS 1.2 with a key derived from the code shown on
the iPad, so both sides must know it). Each position carries its accuracy and time, corrected for the difference between the
two clocks. When positions stop, in a tunnel for example, the app goes on along the route or the last heading at the car's
speed for up to 3 minutes, and marks that stretch as estimated.

**`PollScheduler`** decides the next request. Each signal has a wanted rate from its group, the visible page
and the alerts. The scheduler picks the most overdue one, packs compatible requests together, and measures
the rate it really achieves. It asks each PID alone once, because the length of an answer must be known to take a shared one
apart, and it lowers the number of values per request if the car can't take six. It is a pure function of time and state, so it is tested without waiting.

**`SignalPlan`** joins the two worlds: it picks the PID that supplies each signal in this car, from the supported list
and the profile. When several control units answer, the engine's is believed.

**`TelemetryHub`**, a value that is copied when read, keeps the latest sample and a short history (about 2 minutes) of each signal for the trend
lines. The UI reads a snapshot once per frame, which separates drawing from the arrival of data.

**`Recorder`** writes in batches once per second, so a crash loses at most a second. A trip starts when the
engine starts and ends after the engine has been off for 3 minutes, so a fuel stop does not split a trip.

**`AlertEngine`** runs rules as `condition → must hold for N seconds → raise → cooldown → clear`. Rules are data
with thresholds from the car's profile. The same engine runs in the app and in `canopy-replay`, so a
threshold can be tried against every recorded drive before it reaches the car.

**`ForecastProvider`** is the interface to the weather; Open-Meteo stands behind it. WeatherKit was planned as a second one and is
**not built**: it needs a paid Apple account and a change to it, and Open-Meteo gives every builder the same screens.

**`Baseline`** keeps one typical value per trip, signal and speed range, and compares the running trip with the middle of the
earlier ones. It counts only warm driving and speaks after five trips.

**`Words`** turns facts into sentences from templates. Apple's on-device model may reword them; `NumberGuard` throws its text
away if a number appears that isn't in the facts, or if it takes longer than 5 s.

## 2.4 Storage

SQLite, through the system's own library without a dependency. One file, in the app's private folder, excluded from iCloud backup by default.

| Table | Holds |
|---|---|
| `vehicle` | profile, hash of the VIN, supported PIDs |
| `trip` | start, end, distance, fuel, vehicle, app version |
| `sample` | trip, signal, time, value |
| `position` | trip, time, latitude, longitude, altitude, speed, accuracy |
| `forecast` | what was predicted for each route point, and when |
| `alert` | rule, start, end, the values that triggered it |
| `baseline` | learned ranges per car, signal and operating condition |

Values are kept once per second, about 10 to 25 signals, so an hour of driving takes a few megabytes. The demo has a file of its
own.

Export: CSV and GPX through the share sheet. Export can cut the start and end of the route to hide home and
work addresses; this is on by default.

## 2.5 Concurrency and drawing

- Swift 6 language mode with complete concurrency checking. OBD, recording and weather are actors; the UI is
  on the main actor.
- Instruments are drawn with SwiftUI `Canvas`, not assembled from many small views.
- Frame rate follows heat: up to 120 Hz when cool, 60 when *fair*, 30 when *serious*. At *serious* the map
  goes flat too. Alerts and recording never slow down.
- The radar needs `MKMapView`: the SwiftUI map in the iOS 27.3 SDK has no tile overlay. The map page wraps it.

## 2.6 Permissions and settings the app needs

| Item | For |
|---|---|
| `UISupportedExternalAccessoryProtocols` | Opening the adapter session |
| Background mode `external-accessory` | Keeping the link while another app is in front |
| Background mode `audio` | Finishing a spoken alert while another app is in front |
| Location | On the iPhone, also with background mode `location`, sending while locked; on the iPad only if its own GPS is switched on |
| Local network and Bonjour service, on both devices | Canopy Link |
| Motion | G-meter and gradient |

## 2.7 Testing

| Level | What | Where |
|---|---|---|
| Unit | Decoding of every PID against known answers, scheduler, rules, wind and sun geometry, fuel model | Mac, every commit |
| Conversation | Whole sessions against the simulated car: slow answers, garbage, disconnection mid-answer, engine off | Mac, every commit |
| Replay | Recorded drives: same input gives the same alerts | Mac; real drives stay private |
| Screens | Each page in day and night themes, for each simulated car | iPad Simulator |
| Car | A written checklist per milestone | The real thing |

Only the last level can prove the adapter link, real polling rates, heat and readability in sunlight. The
roadmap marks those checks separately, and they are never reported as done from Simulator results.
