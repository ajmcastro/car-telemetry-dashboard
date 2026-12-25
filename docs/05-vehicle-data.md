# 5. Vehicle data

What the car can tell us, how we ask, and how often. Availability comes from the author's own logs made
with the MX+ and OBDLink's app; other cars will differ, so the app always **asks the car what it
supports** instead of assuming.

## 5.1 Talking to the adapter

The MX+ takes text commands and answers in text, ending with a `>` prompt. It understands the common
ELM327 commands (`AT…`) and faster ones of its own (`ST…`).

```
connect ─► identify (ATI, STDI) ─► quiet mode (ATE0, ATL0, ATS0, ATH1)
        ─► find the protocol (ATSP0, then 0100) ─► supported PIDs (0100, 0120 … 01C0)
        ─► VIN (0902) ─► pick the car's profile ─► poll
```

Requests are hexadecimal: `010C` asks for engine speed, and the answer `41 0C 1A F8` means
(0x1AF8) / 4 = 1726 rpm. On CAN cars, `010C0D11` asks for three values at once (up to six).

**Read-only guarantee.** The command layer accepts modes 01, 02, 03, 07, 09 and 0A, plus a fixed list of
adapter settings. Everything else is rejected in code and covered by a test: mode 04 (clear codes), 08
(tests), and manufacturer requests.

### Measured in the first car test (M0, December 2026, petrol car)

| | |
|---|---|
| Accessory | OBDLink MX+, model MX201, firmware 2.0.0, hardware 1.0.0 |
| Protocol string | `com.obdlink`; the session opens, and no approval by the maker was needed for a self-built app |
| `ATI`, `STDI` | `ELM327 v1.4b`, `OBDLink MX+ r3.1.3` (the hardware revision, not the firmware) |
| Firmware | 5.13.1, the current one, read in OBDLink's own app on 25 December 2026. Canopy logs it with `STI` |
| `ATDPN` | `A7`: CAN, 29-bit identifiers, 500 kbit/s |
| Speed | about 20 single-value requests per second, so RPM about 10 times per second |
| First answer after `ATSP0` | about 5 s, while the adapter looks for the protocol. M1 can remember the protocol per car |
| Speed (`0D`) against GPS | equal, median ratio 1.00 above 40 km/h. The car's own dial may read higher |

| Event | What happened |
|---|---|
| Engine off and on | One `NO DATA`, then values again by themselves |
| Ignition off | `NO DATA` in 0.1–0.2 s: the adapter keeps answering |
| Adapter unplugged | No answers, then iPadOS reports it disconnected after 4 to 10 s |
| Plugged in again | Back by itself **once the iPad has the Bluetooth connection**. The adapter holds one device at a time, and a paired iPhone may take it first |
| Another app in front | Values keep coming, a little slower |
| **Adapter stalled** | Once, 30 s into the drive: connected, but no answer at all for 2 minutes, until it was unplugged. Cause unknown |

### Measured in the three cars (M1, 25 December 2026)

| | CX-5 | CX-60 | MX-5 |
|---|---|---|---|
| Protocol | 7: CAN, 29-bit | 6: CAN, 11-bit, four control units answer | 6: CAN, 11-bit |
| Requests per second | 19.5 | 14.5–15 | 18 |
| Values per second | 83 | 74 | 46 |
| RPM per second, median | 9.0 | 7.1–7.5 | 8.4 |

The outside temperature (`46`) reads higher than the CX-60's own display. That sensor sits where the engine warms it, so the
app shows the forecast in the status strip, labels the car's value *sensor*, and hints at ice from 5 °C already.

### When the adapter stalls

A stall and an ignition that is off look alike from a missing answer. The app asks the adapter for its name to tell them
apart. If that stays unanswered too, the adapter itself hangs, and the app opens a new session after 2 s, three times, then
after 12 s, then every 30 s. After the fourth attempt it says: *unplug it and plug it in*.

| Seen | What ended it |
|---|---|
| CX-5, M0 | Unplugging |
| CX-60, after 20 minutes | Unplugging. More than 20 new sessions, Bluetooth off and on, pairing again and restarting the app didn't help |
| MX-5, after 9 minutes | A new session, after 19 s |

In all cases the adapter stayed connected and answered nothing, not even its own name. The app can't restart it: it has no
command for that which works in this state. **The cause is not known**, but this is:

- **Not old firmware.** The adapter already had 5.13.1, the current version, during the drives of 25 December 2026. An earlier version
  of this page blamed the firmware, because it took the hardware revision `r3.1.3` for the firmware version.
- **The stall begins inside an answer.** In the CX-60 and the MX-5 the log shows the car's answer arriving in part, without the adapter's
  closing `>`. So the car was answering, and the adapter or its Bluetooth side stopped passing data on.
- **No warning before it.** The request rate was normal until the last seconds, the iPad's Wi-Fi didn't change in the
  two minutes before, and heat was nominal. The stalls came after about 8,000 (CX-5, MX-5) and 21,000 requests (CX-60), so no fixed number.
- **In the CX-60 it was not the app alone**, since restarting the app didn't help and unplugging did. Whether Canopy's fast requests
  provoke it is open. A drive with OBDLink's own app instead of Canopy is the next test.

From now on the log holds the firmware version of every session.
Source: [firmware notice](https://community.cyanlabs.net/t/scantool-obdlink-mx-firmware-notice-version-5-13-0-5-13-1-available/27238).

## 5.2 Polling plan

| Group | Signals | Wanted every |
|---|---|---|
| Fast | RPM, speed, gear, pedal, torque | 0.1 s |
| Page | load, air flow, intake pressure, throttle, mixture, fuel rate, hybrid current | 1 s |
| Slow | about 25: temperatures, levels, voltage, trims | 5 s |
| Once | reference torque | – |

The most overdue value is asked next, and up to five others that are at least 40% due travel along. In a model with the
20 requests per second measured in M0, that gives the fast group about 10 answers per second, page values 2, and
slow ones one every 2 s. One value per request would give less than half of it. The cars reached 7 to 9 per second in the fast
group ([table](#measured-in-the-three-cars-m1-25-december-2026)).

Rules that keep it stable: one request in flight at a time; a value left out of shared answers three times is asked
alone, and if it stays silent, less often; alert signals (such as coolant, oil, voltage) are never slowed; values that
can't be true are thrown away and counted.

## 5.3 Signals by group

✔ = varied during the author's drives. **–** = not seen in the logs. The groups are the app's pages.

| Signal | PID | CX-5 petrol MHEV | CX-60 diesel MHEV | MX-5 petrol |
|---|---|---|---|---|
| **FLY** | | | | |
| Speed | 0D | ✔ | ✔ | ✔ |
| Engine speed | 0C | ✔ | ✔ | ✔ |
| Gear | A4 | ✔ | ✔ | – (estimated from RPM and speed) |
| Accelerator pedal | 49 | ✔ | ✔ | ✔ |
| **ENGINE** | | | | |
| Load | 04, 43 | ✔ | ✔ | ✔ |
| Actual torque (× reference, 63) | 62 | ✔ | ✔ | – |
| Air flow | 10 / 66 | ✔ | ✔ (66) | ✔ (10) |
| Intake pressure, boost | 0B / 87 | ✔ | ✔ (87) | ✔ (0B) |
| Turbo vane position | 71 | – | ✔ | – |
| Throttle | 11 | ✔ | ✔ | ✔ |
| Ignition advance | 0E | ✔ | – | ✔ |
| Mixture (lambda) | 34 / 8C | ✔ | ✔ (8C) | ✔ |
| Fuel trims, short and long | 06, 07 | ✔ | – | ✔ |
| Fuel rail pressure | 23, 59, 6D | ✔ | ✔ | ✔ (59) |
| **SYSTEMS** | | | | |
| Coolant temperature | 05 | ✔ | ✔ | ✔ |
| Oil temperature | 5C | – | ✔ | – |
| Intake air temperature | 0F, 68 | ✔ | ✔ | ✔ |
| Charge air cooler temperature | 77 | – | ✔ | – |
| Catalyst / exhaust temperature | 3C / 78 | ✔ (3C) | ✔ (78) | ✔ (3C) |
| 12 V system voltage | 42 | ✔ | ✔ | ✔ |
| Particulate filter pressure | 7A | – | ✔ | – |
| Regeneration status and trigger | 8B | – | ✔ | – |
| AdBlue level, quality, temperature | 85, 9B | – | ✔ | – |
| **FUEL** | | | | |
| Tank level | 2F | ✔ | ✔ | ✔ |
| Fuel rate | 5E, 9D | ✔ | ✔ | – (from air flow and mixture) |
| Hybrid battery charge | 5B | ✔ | ✔ | – |
| Hybrid battery current | 9A | ✔ | ✔ | – |
| **LOG** | | | | |
| Odometer | A6 | ✔ | – | – |
| Outside temperature | 46 | – | ✔ | – (forecast) |
| Barometric pressure | 33 | ✔ | ✔ | ✔ |
| Time since start | 1F | ✔ | ✔ | ✔ |
| Stored, pending, permanent codes | modes 03, 07, 0A | not tried yet | not tried yet | not tried yet |

Lessons already visible in the logs:

- **The three cars share a core of about 15 signals and then diverge.** Pages are built from what the car
  answers; a missing gauge gives its space to another instead of showing "--".
- **Newer cars answer newer PIDs.** The CX-60 uses 66, 87 and 8C where the MX-5 uses 10, 0B and 34. The app
  works with *signals*, each with an ordered list of PIDs that can supply it.
- **The sign of the hybrid battery current differs between cars** (confirmed: negative is charging in the CX-5, positive in
  the CX-60), so "charging" is decided per profile and
  never guessed.
- **Oil temperature is only on the CX-60.** The warm-up feature uses coolant and elapsed time elsewhere, and
  says that it is an estimate.

## 5.4 Values we compute

| Value | From | Notes |
|---|---|---|
| Torque, power | (actual torque % − friction %, PID 8E) × reference torque × RPM | Only where 62 and 63 exist. The reported torque includes friction: 11–13% when idling. Without 8E, marked as an estimate |
| Boost | intake pressure − barometric pressure | |
| Consumption now | fuel rate ÷ speed | L/h below 5 km/h, where L/100 km means nothing |
| Fuel rate without 5E | air flow ÷ (14.1 × lambda); zero when lambda reaches 2 | Petrol only; marked as an estimate. Against the CX-5's own 5E it reads about 8% low |
| Gear without A4 | RPM ÷ speed, matched to the ratios in the profile | Hidden when unclear |
| Acceleration, G | iPad motion sensors, aligned to the car | Alignment learned on a straight start |
| Gradient | barometer + distance | Smoothed over about 200 m |
| Headwind, crosswind | forecast wind and heading | Forecast, not measured: labelled as such |

## 5.5 Car profiles

One small JSON file per car type in `Packages/CockpitKit/Sources/Telemetry/Profiles`, chosen from the first characters of
the VIN and the fuel: name, fuel, tank size, redline, gear ratios, preferred PID for a signal, sign of the hybrid current.
Weight and drag are there for the fuel estimate. Without a
profile the app still works from standard PIDs, using cautious defaults. Contributing one needs no Swift.

Profiles hold **no VIN**. The app keeps the VIN in memory only and stores a one-way hash to recognise a car it already
knows. The red zones come from photos of the three dashboards.
