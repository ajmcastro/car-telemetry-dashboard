# Canopy

**A cockpit for your car, on an iPad.** Live engine data from an OBDLink MX+, your trip on a map, and the
weather you are about to drive into, laid out like the panoramic display of a modern jet.

![The DRIVE page: dial with speed, RPM and gear, map, small panels and the weather ahead](docs/images/drive.png)

*Canopy in the iPad Simulator, with the simulated car.*

> [!NOTE]
> **Status: version 0.9, before its first drive.** The data engine has been tested in three cars; the cockpit on top of it only
> on the Mac and in the Simulator. What is open is in the [roadmap](docs/04-roadmap.md). "Canopy" is a working name.

> [!IMPORTANT]
> Canopy is **advisory only**. It does not replace your car's instruments and must not distract you from
> driving. It only reads from the car and never writes to it. Check your country's rules on screens in cars.

## What it does

| | |
|---|---|
| **Drive data, live** | Speed, RPM, gear, power, temperatures, boost, fuel, hybrid battery and more, grouped by what affects what |
| **Trip on the map** | Your track as you drive, coloured by speed, consumption or altitude. Saved, replayable, exportable |
| **Weather ahead** | Rain, crosswind, fog, ice risk and low sun, at the place and time *you* will meet them |
| **Master Caution** | One light and one sentence when something needs you. Silence otherwise |
| **Fuel you can trust** | Whether you arrive with your reserve, given wind, hills and your car's habits |
| **Knows your car** | Notices when a value isn't normal *for this car*, before a warning lamp does |
| **Voice** | Short callouts, a briefing before leaving and a debrief on arrival, in English and Portuguese |
| **Private** | No account, no analytics, no server. Drives stay on your devices |

## What you need

| | |
|---|---|
| **iPad** | iPadOS 27. Designed for the 11" iPad Pro (M5) |
| **iPhone** | Only with a Wi-Fi iPad, which has no GPS. A small companion app, Canopy Link, sends the iPhone's position to the iPad, and its hotspot provides internet for map and weather. A cellular iPad does not need it |
| **Adapter** | [OBDLink MX+](https://www.obdlink.com/products/obdlink-mxp/). Generic ELM327 Bluetooth adapters will not work |
| **Car** | One with standard OBD-II data: in the EU, petrol from 2001 and diesel from 2004. Planned around a Mazda CX-5, CX-60 and MX-5 |
| **To build** | A Mac with Xcode 27 and an Apple account |
| **In the car** | A firm mount clear of airbags, and a USB-C charger of 30 W or more |

No adapter or car? A simulated car runs the whole app, in the iPad Simulator too.

**Free or paid Apple account?** Both are meant to work; only a paid one has been tried. With a free account, an installed app has
to be reinstalled from Xcode every 7 days.

## Getting started

1. Clone the repository and open `App/Canopy.xcodeproj` in Xcode 27.
2. Choose the scheme *Canopy* and an iPad Simulator, then Run. A simulated car starts by itself.
3. For your own iPad and iPhone, follow [Building](docs/10-building.md), then the [user guide](docs/09-user-guide.md).

![The MAP page: a route coloured by the weather at the time you get there](docs/images/route.png)

## Documents

| | |
|---|---|
| [1. Analysis](docs/01-analysis.md) | What is possible, risks, decisions, proposed intelligent features |
| [2. Architecture](docs/02-architecture.md) | How the app is built and tested |
| [3. Cockpit design](docs/03-cockpit-design.md) | Pages, alerts, themes |
| [4. Roadmap](docs/04-roadmap.md) | Milestones and when each is done |
| [5. Vehicle data](docs/05-vehicle-data.md) | Signals, polling, what each car answers |
| [6. M0 car test](docs/06-m0-car-test.md) | Checklist and results of the first test with the real adapter |
| [7. M1 car test](docs/07-m1-car-test.md) | Checklist and results for the data engine, in each car |
| [8. Cockpit car test](docs/08-cockpit-car-test.md) | Checklist for everything built since |
| [9. User guide](docs/09-user-guide.md) | Setting up, the pages, alerts, when something is missing |
| [10. Building](docs/10-building.md) | From a clone to your devices; launch arguments; adding a car |
| [Changelog](CHANGELOG.md) | What changed |

## Contributing

Ideas are welcome, above all from people with other cars. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

[MIT](LICENSE). Weather, radar and map data have their own terms, listed in the
[analysis](docs/01-analysis.md#18-weather-maps-and-what-they-cost). In particular, the optional radar source is for
personal and educational use only.

Not affiliated with OBD Solutions, Apple, Mazda or any aircraft manufacturer. OBDLink is a trademark of its
owner.
