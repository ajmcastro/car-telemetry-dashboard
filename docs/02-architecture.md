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
        WX["WeatherKit or<br/>Open-Meteo"]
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
  Canopy/                     # pages, instruments, map, app start-up
  CanopyLink/                 # small iPhone app: sends its position to the iPad
  Config/                     # Base.xcconfig, Info.plist, Signing.local.xcconfig.example
Packages/CockpitKit/          # all logic; builds for iPadOS and macOS
  Sources/
    OBDKit/                   # commands, session, decoding, scheduler, trouble codes. No dependencies
    OBDSimulator/             # simulated cars that answer adapter commands
    Telemetry/                # signals, hub, computed values, car profiles (JSON), event log
    PositionLink/             # iPhone-to-iPad messages, pairing, choice of source
    Trips/                    # recording, storage, export
    RouteWeather/             # route sampling, forecast providers, threats, glare, wind
    Intelligence/             # alerts, fuel, phase, baselines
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
app opens a new session 2 s after one ends. While the ignition is off it asks every 2 s for a minute, then every
10 s, to let a parked car sleep. If the adapter itself is silent, it ends the session so that a new one can help.

**`PositionSource`** has two versions: the iPad's own Core Location, and Canopy Link on the iPhone. The link finds the
iPad with Bonjour and sends small messages over an encrypted connection, set up once with a code shown on the
iPad. Each position carries its accuracy and time, corrected for the difference between the two clocks. A selector takes
the best fresh source and marks bridged positions as estimated.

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

**`ForecastProvider`** has two versions, WeatherKit and Open-Meteo. The build picks WeatherKit only when the
signing configuration enables it.

## 2.4 Storage

SQLite, one file, in the app's private folder, excluded from iCloud backup by default.

| Table | Holds |
|---|---|
| `vehicle` | profile, hash of the VIN, supported PIDs |
| `trip` | start, end, distance, fuel, vehicle, app version |
| `sample` | trip, signal, time, value |
| `position` | trip, time, latitude, longitude, altitude, speed, accuracy |
| `forecast` | what was predicted for each route point, and when |
| `alert` | rule, start, end, the values that triggered it |
| `baseline` | learned ranges per car, signal and operating condition |

At 30 samples per second an hour of driving is about 108,000 rows, a few megabytes.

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
| Location, with background mode `location` | Map and trip recording; on the iPhone, sending while locked |
| Local network and Bonjour service, on both devices | Canopy Link |
| Motion | G-meter and gradient |
| WeatherKit capability | Only builds that use WeatherKit |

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
