# 7. M1 car test

Shows whether the data engine keeps its promises in each real car. Also covers what M0 left open.
Repeat parts A and B in every car; the CX-5 first. **The driver only drives.**

Before the first car: open Canopy once at home, because it was reinstalled. The iPhone must have forgotten the MX+
(Settings › Bluetooth), or it may take the connection.

## A. Parked, 5 minutes

1. Plug in the MX+, ignition on, open Canopy and Canopy Link. *Mark* the car (CX-5, CX-60 or MX-5).
2. The card must name the right car and turn **Live**. If it says *Unknown car*, carry on: the log shows why.
3. Start the engine. Look through the values: does anything look impossible? Compare coolant, fuel level and, if the car
   shows them, outside temperature and odometer.
4. *Mark › Engine off*, switch off for 30 s, *Mark › Engine on*, start. Values must return by themselves.
5. Only once, in any car: check that Canopy Link says *Connected*, *Mark › Hotspot off*, turn it off for 30 s,
   *Mark › Hotspot on*, turn it on. Don't open Canopy Link again.

## B. Driving, 30 minutes or more

1. *Mark › Drive starts*. iPhone locked, Canopy in front.
2. If values stop, leave the adapter plugged in for a minute. The app should reconnect by itself.
3. Parked: *Mark › Drive ends*.

## C. Afterwards

Connect the iPad to the same Wi-Fi as the Mac, unlocked, and say which cars were driven.

## Results, 25 December 2026

| Check | Passes when | CX-5 | CX-60 | MX-5 |
|---|---|---|---|---|
| Car recognised | Right name on the card | ✔ | ✔ | ✔ |
| RPM and speed | 5 per second or more for 30 minutes | ✔ 9.0 (41 min) | **✘** 7.1–7.5, but only 20 min until the stall | ✔ 8.4 (35 min) |
| Values plausible | None rejected without a reason, none odd | ✔ | Outside temperature above the car's display; 2 values rejected | ✔ |
| Engine off and on | Values back within 15 s, no touch | ✔ | ✔ | ✔ at most 6 s in all three |
| Adapter stall, if one happens | Recovers without replugging | none | **✘ only replugging helped** | ✔ by itself after 19 s |
| Hotspot off and on | Position returns by itself; time noted | ✔ longest gap 36 s | – | – |
| Red zone of the rev counter | | 6,500 (hatched from 6,000) | 5,000 | 7,500 (dashed from 7,000) |

The rate is the median; 95 % of the time it was at least 7.9, 5.9 and 7.3 per second. Position came once per second, the
internet stayed on and the iPad didn't get warm. What is known about the stall is in
[Vehicle data](05-vehicle-data.md#when-the-adapter-stalls). The next test is the [cockpit car test](08-cockpit-car-test.md).
