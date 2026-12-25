# 9. User guide

> [!IMPORTANT]
> Your car's own instruments and warnings decide. Canopy can be wrong, late or silent. Set everything up before leaving.

## Try it without a car

In the iPad Simulator a simulated car starts by itself. On an iPad: *Settings › Demo with a simulated car*. The demo can also
overheat, set trouble codes, meet a storm and lose its adapter. **DEMO** stands at the top as long as it runs, and its trips
are kept apart from yours.

## Setting up, once

1. **Mount** the iPad firmly, away from airbags and out of your view of the road, on a USB-C charger of 30 W or more.
2. **Adapter:** plug the MX+ into the car's OBD socket and switch the ignition on. Press its button, then *Settings › Pair the MX+*.
   It serves one device at a time: if your iPhone knows it too, forget it there, and close the OBDLink app.
3. **iPhone** (for a Wi-Fi iPad): open Canopy Link, allow location and local network, and type the code from the iPad's
   *Settings › iPhone*. Once is enough.

## Every drive

1. Switch on the iPhone's hotspot and join it from the iPad. Open Canopy Link, then lock the iPhone.
2. Open Canopy. After the start the car appears by itself, and the trip is recorded by itself.
3. If you want to know the weather, the arrival time and the fuel for the way: *MAP › Destination*, before leaving.

Above 5 km/h, settings, trips and typing are locked. A passenger can hold the lock at the top for two seconds.

## The pages

![DRIVE page: dial with speed, RPM and gear, map, four small panels, weather strip](images/drive.png)

**DRIVE.** The dial, the map and one line per system. Tap a small panel to swap it with the map. The strip at the bottom is the
weather of the next hours, or of your route.

![MAP page with a route coloured by weather](images/route.png)

**MAP.** Behind you, your track coloured by speed, consumption or altitude: tap the legend to change it. Ahead, the route with
the weather *at the time you get there*. The three buttons follow the car, show the area, or show the whole route.

![SYSTEMS page of a diesel in the day theme](images/systems.png)

**SYSTEMS** shows temperatures, electrics and, in a diesel, exhaust treatment. The darker part of each bar is the normal range.
**ENGINE** goes from pedal to torque, and **FUEL** says whether you arrive with your reserve. Pages show only what your car offers.

**LOG.** Your trips, each with a summary, replay on the instruments, and export. GPX leaves out the first and last 500 m; CSV
holds no positions. Next to it the car's trouble codes, explained. Canopy can't clear them.

## Alerts

![A red warning in the status strip](images/warning.png)

| | Meaning | Sound |
|---|---|---|
| **WARNING**, red | Act now, such as an overheating engine | Spoken again every 20 s until you tap ✓ |
| **CAUTION**, amber | Needs you soon, such as heavy rain ahead | Spoken once |
| **Advisory**, blue | Good to know, such as filter regeneration | None |

Tap the alert to see the page that explains it, or ✓ to accept it. A small sign on a page button shows where something is active.

*Not like your car* appears after five warm trips: a value differs from what is usual in **your** car at that speed.

## When something is missing

| You see | Do |
|---|---|
| **no car** | Ignition on? Adapter in its socket, its light on? Is another device connected to it? |
| **Adapter stuck** | When parked, unplug it and plug it in again. If it happens often, check with the OBDLink app that its firmware is current |
| **no GPS** | Is Canopy Link open and the hotspot on? Without a position the car's values go on |
| *An iPhone tried with another code* | Type the code again in Canopy Link |
| iPhone: *Found, but no connection* | Open Canopy on the iPad, and type the code again. If that doesn't help, type the address from the iPad's settings |
| Grey numbers | They are old; the dial says how old |
| No weather | It needs the internet, so the hotspot. The last forecast stays, with its age |

## Your data

Trips stay on the iPad and are not in its iCloud backup. There is no account and no analytics. What leaves the iPad:

| To | What | When |
|---|---|---|
| Open-Meteo | Places rounded to about 1 km | Weather and heights along the route |
| Apple | Map section, destination and position | Map, search and routes |
| IPMA | Nothing about you | Official warnings in Portugal |
| RainViewer | The map section | Only with the radar on |
