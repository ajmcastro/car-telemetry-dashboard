# 3. Cockpit design

![Concept of the FLY page: speed and engine dial, route map with a rain cell, four small panels, a weather timeline and a page rail](images/cockpit-concept.svg)

*Concept drawing, not a screenshot. Values are illustrative. Size: 1210 × 834 pt, the 11" iPad Pro in landscape.*

## 3.1 Principles

1. **Dark and quiet when all is well.** Colour is reserved for meaning. A normal cockpit is grey, white and one
   accent.
2. **Position before number.** Each value sits on a bar with its normal range marked, so "in the middle"
   can be seen without reading.
3. **The same thing in the same place.** Status strip on top, page rail on the left, weather timeline at the
   bottom, on every page.
4. **Everything has an age.** Old data goes grey and shows how old it is.
5. **One tap.** No swipes, long presses or menus are needed while driving.

## 3.2 Layout

| Area | Content |
|---|---|
| **Status strip** | Adapter link and real data rate, position accuracy and source (iPhone, iPad), driving phase, **the one current alert**, outside temperature, arrival time, clock |
| **Two main portals** | The page's main instrument and its companion |
| **Four sub-portals** | Small live summaries. Tapping one swaps it into the right-hand portal |
| **Weather timeline** | The next hours of the route as a strip: rain, wind, low sun, ice risk, placed at the distance and time you reach them |
| **Page rail** | Six fixed buttons, 76 pt wide and more than 120 pt tall. A dot marks a page with an active alert |

The rail belongs on the side nearest the driver. With the iPad in the centre of a left-hand-drive car that is
the **left**, which is the default; the drawing shows the right-hand-drive version. It is a setting.

## 3.3 Pages: values that belong together

Grouping follows cause and effect, not the PID list: each page answers one question.

| Page | Question | Shown together, and why |
|---|---|---|
| **FLY** | Is everything fine, and what is next? | Speed, RPM, gear, power; map; one line per system |
| **ENG** | What is the engine doing, and why? | Pedal → throttle → air → boost → fuel → torque, drawn as a chain. A weak link is visible: pedal down, air flat, boost low |
| **SYS** | Is it healthy? | *Heat*: coolant, oil, intake, exhaust. *Electrics*: 12 V system, hybrid battery. *Exhaust treatment* (diesel): filter pressure, regeneration, AdBlue |
| **FUEL** | Will I get there, and what does it cost? | Consumption now and average, tank, range, reserve on arrival, effect of wind and climb, fuel stops |
| **NAV** | Where am I, and what weather is coming? | Full-screen map: track coloured by speed, consumption or altitude; route coloured by weather; radar; wind; warnings |
| **LOG** | What happened? | Trips, replay, trouble codes, debrief. Mostly for when parked |

The G-meter is one of the small panels.

The gear stands large between RPM and power, because two of the three cars don't show it themselves. The status strip shows
what the car is doing (*Warming up*, *Town*, *Cruise*). Pages can follow that by themselves; it is **off by default**, and a
page chosen by hand stays for 10 minutes.

## 3.4 NAV in detail

- **Behind the car:** the track already driven, coloured by a chosen value.
- **Ahead:** the route, coloured by the worst weather expected *when you get there*, with a tag at each
  threat: time, intensity, wind.
- **Overlays:** fuel stations when needed, and rain radar if switched on. Wind and official warnings appear as words, not arrows.
- **Without a destination:** the app shows the weather around the car and in the direction of travel. It does
  not pretend to know the route.

The destination is set before leaving, by search, favourite or recent trip.

## 3.5 Alerts

| Level | Colour | Sound | Example |
|---|---|---|---|
| **Warning** | Red, strip and page edge | Tone + voice, repeated until acknowledged | Coolant above the car's limit |
| **Caution** | Amber | One tone + voice | Heavy rain in 34 km; will arrive below reserve |
| **Advisory** | Cyan | None | Filter regeneration started |

- One alert at a time in the strip, the most urgent first; the others wait as a count.
- Tapping it opens the page that explains it, with the values behind it.
- Colour is never the only sign: level is also given by word and shape.
- Every alert says **what** and **what to do**, in at most eight words.

## 3.6 Themes and type

| Theme | Use |
|---|---|
| **Night** | Near-black background, white and cyan. True black suits the OLED screen |
| **Night, dimmed** | Red-shifted and low light, for unlit roads |
| **Day** | Light background, dark thick strokes, for direct sun |

Automatic by sun position and ambient light, or fixed by hand. Font: SF Pro with fixed-width digits, so numbers
don't jump. Main value 148 pt, secondary values at least 28 pt, labels at least 14 pt; **labels are never needed
to understand a normal state**. Final sizes are decided in the car, at arm's length: see the [car test](08-cockpit-car-test.md).

English and Portuguese from the first page. Units: km and L/100 km or miles and mpg, °C or °F.

## 3.7 While moving

Above 5 km/h the app hides settings, trip history, text entry and exports. Pages, map zoom presets, alert
acknowledgement and voice mute stay. A passenger can unlock the rest with a deliberate two-second hold.

## 3.8 Look and naming

The style borrows ideas from modern avionics: portals, a rail of keys, caution colours. It does not copy
any manufacturer's screens, symbols, logos or names.
