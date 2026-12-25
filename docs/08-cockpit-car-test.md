# 8. Cockpit car test

Settles what only the real iPad and cars can show for M1 to M9. It doesn't need to happen in one day: part A once, part B in
every car, the rest when it fits. **The driver only drives**; a passenger or a stop does the rest. Marks and results can also be
told from memory afterwards, because the app logs the times.

## A. At home, once, 15 minutes

1. **Close OBDLink's own app completely**, so that it doesn't hold the adapter. The firmware is already current (5.13.1). If the adapter
   hangs again, note the time: [when the adapter stalls](05-vehicle-data.md#when-the-adapter-stalls).
   After a hang, make one drive of 30 minutes or more in the same car with OBDLink's own app showing live values and Canopy closed. If that
   hangs too, the fault is not in Canopy and OBDLink's support should hear about it.
2. Open **Canopy** on the iPad, read the notice and choose the language.
3. **Pair the iPhone again.** On the iPad: *Settings › iPhone* shows a code. Type it once into the new **Canopy Link** on the iPhone.
   The old Canopy Link can't connect any more.
4. *Settings › Alerts › Try the voice*, and set the fuel reserve and price.
5. *Settings › Demo with a simulated car*, look around, switch on *Overheating and trouble codes*, then switch the demo off.

## B. In every car

1. Parked, engine on: does the DRIVE page name nothing wrong and miss nothing? Compare coolant, tank and range with the car.
2. *LOG › Read again*: are there trouble codes, and does the car agree (no lamp, no codes)?
3. Note the car's **trip meter** (set it to 0) before leaving.
4. Drive 30 minutes or more. Look, only briefly: is speed, RPM and gear readable at a glance? Anything too small?
5. If values stop, leave the adapter alone for two minutes. The app says when to unplug it. Note what helped.
6. Afterwards compare the trip in *LOG* with the car: distance and L/100 km.

## C. Once, in any car

| | Do | Passes when |
|---|---|---|
| **Map** | Set a destination over 50 km away before leaving | Route, arrival time and fuel on arrival make sense |
| **Weather** | On three trips with changing weather, compare | What was announced is what you met, at about that place and time |
| **Tunnel** | Drive through one | The line goes on dashed, then joins the road again |
| **Hotspot** | iPhone locked, hotspot off for 30 s and on | Position returns by itself |
| **Voice** | Listen on the motorway, with music | Clear, and the music comes back |
| **Light** | Night on an unlit road, and direct sun | Readable, not dazzling. Which theme? |
| **Long drive** | Two hours or more, on the charger | No crash, no touch needed, no gap over 15 s, a rest reminder at 2 h |
| **Heat** | One hour in warm weather | The iPad doesn't shut down |
| **CX-60** | Compare regeneration and AdBlue with the OBDLink app, one after the other | Same values |
| **Battery** | Adapter left plugged in for a week | The car starts as usual |

## D. Afterwards

iPad and iPhone on the Mac's Wi-Fi, unlocked. Say which cars and what you noticed.

| Check | CX-5 | CX-60 | MX-5 |
|---|---|---|---|
| Firmware version (in the log, after `STI`) | | same adapter | same adapter |
| Values for 30 minutes without unplugging | | | |
| Distance within 2 % of the trip meter | | | |
| Consumption near the car's own | | | |
| Trouble codes read | | | |
| False or missing alerts | | | |
| Readable at a glance | | | |
