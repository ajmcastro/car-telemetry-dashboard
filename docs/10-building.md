# 10. Building

You need a Mac with Xcode 27. The project has no outside dependencies.

## In the Simulator

1. `git clone https://github.com/ajmcastro/car-telemetry-dashboard.git`
2. Open `App/Canopy.xcodeproj`, choose the scheme **Canopy** and an iPad, and press Run. A simulated car starts by itself.

## On your iPad and iPhone

1. Copy `App/Config/Signing.local.xcconfig.example` to `App/Config/Signing.local.xcconfig`. Fill in your team ID and a prefix of your own, such as
   `com.yourname`. Git ignores this file.
2. On each device, switch on *Settings › Privacy & Security › Developer Mode*.
3. Run **Canopy** on the iPad and **CanopyLink** on the iPhone.
4. The first time, trust yourself under *Settings › General › VPN & Device Management*.

A free Apple account should do, but an app then has to be installed again every 7 days. This has not been tried yet.

## Tests

```bash
cd Packages/CockpitKit && swift test
```

Launch arguments make single screens quick to reach (*Product › Scheme › Edit Scheme › Arguments*):

| Argument | |
|---|---|
| `-car petrol\|diesel\|roadster` | The simulated car |
| `-page fly\|eng\|sys\|fuel\|nav\|log` | First page |
| `-theme night\|dimmed\|day` `-language en\|pt-PT` | Look |
| `-noticeSeen YES` | Skips the first notice |
| `-faults YES` `-storm YES` | Overheating and trouble codes; bad weather |
| `-hangAfter 10 -hangFor 60` | The adapter hangs, in seconds |
| `-destination 41.15,-8.61` | Starts with a route |
| `-realPhone YES` | Waits for a real Canopy Link instead of the simulated position |
| `-simulated` | The simulated car on a real iPad |

## Trying the alerts on a recorded drive

```bash
cd Packages/CockpitKit && swift run canopy-replay ../../Samples/demo-petrol.csv --profile mazda-cx5-2026 --fault coolant:40:200
```

It lists what the app would have said, and with `--fault` adds a slowly growing error to one signal. The sample comes from the
simulated car. Export your own drives as CSV from *LOG*; don't publish them.

## Adding a car

Most cars work without a profile. One adds the red zone, tank size, normal ranges and gear ratios: copy a file in
`Packages/CockpitKit/Sources/Telemetry/Profiles`, adapt it, and see [Contributing](../CONTRIBUTING.md). No Swift needed.
