# CLAUDE.md

Canopy (working name): a native iPadOS cockpit dashboard for car data from an OBDLink MX+, with map, weather
ahead and on-device intelligence. The repository is public.

**New milestones are started only when the owner says so.** M1 to M10 were released together on 25 December 2026. The plan
and its status are in `docs/04-roadmap.md`; update it, and any document the work changes, in the same change.

Status: M2 to M10 built, car test (`docs/08-cockpit-car-test.md`) pending; open points are in `docs/04-roadmap.md`.

## Commands

```bash
cd Packages/CockpitKit && swift test        # all logic; --filter OBDSessionTests for one suite
xcodebuild -project App/Canopy.xcodeproj -scheme Canopy -destination "generic/platform=iOS Simulator" -derivedDataPath .build/DerivedData ARCHS=arm64 build
scripts/check-private-data.sh                # before every commit
```

Schemes: `Canopy` (iPad), `CanopyLink` (iPhone). In the Simulator the car is simulated (`-car petrol|diesel|roadster`); on a
device, launch with `-simulated`. More launch arguments (page, theme, faults, storm, hang) are in `docs/10-building.md`. With `Signing.local.xcconfig` the Simulator build has that bundle ID too.
Logs are in each app's Documents folder. The default bundle IDs are `dev.local.canopy[.link]`.

`swift run canopy-replay drive.csv --profile …` runs the alert rules over a drive. New signal: field in `OBDKit/PIDTable` with a known answer in the tests, then a case in `Telemetry/Signal`.

## Rules

- **Read-only towards the car.** Only modes 01, 02, 03, 07, 09, 0A and a fixed list of adapter settings.
- The MX+ is Bluetooth Classic: ExternalAccessory, never CoreBluetooth. The Simulator can't reach it.
- The owner's iPad is Wi-Fi only: position and internet come from an iPhone (companion app Canopy Link + hotspot).
- Logic in `Packages/CockpitKit`, tested on the Mac; the app is a thin shell.
- Pages and alerts read signals from the hub, never PIDs.
- The language model only words facts already computed. It never supplies numbers, diagnoses or alerts.
- Never commit a VIN, a position, a real drive, a team ID or `Signing.local.xcconfig`.
- Checks marked 🚗 in the roadmap need the real iPad and car. Never report them as done from the Simulator.
- UI text in English and Portuguese (Portugal).
- Briefly explain Swift and iOS concepts that new code introduces.
