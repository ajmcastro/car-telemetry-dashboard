# 6. M0 car test

Settles two questions: does the MX+ talk to our app, and does the iPhone's position reach the iPad?
Do parts A and B **parked**. In part C the driver only drives.

The iPad app writes everything to a log: rates, gaps and adapter answers, but no positions, VIN or serial number.

## A. At home, 5 minutes

1. iPad and iPhone on the same Wi-Fi. Open **Canopy** on the iPad and **Canopy Link** on the iPhone.
2. On both, allow **Local Network**. On the iPhone, also allow **Location › While Using the App**, with *Precise* on.
3. The iPad should show the iPhone as connected and a map. Lock the iPhone: *Last position* must stay below 3 s.

If the iPhone doesn't find the iPad, type the address shown under *This iPad* into Canopy Link.

## B. In the car, parked, 10 minutes

**Position through the hotspot**

1. iPhone: Settings › Personal Hotspot › *Allow Others to Join*. iPad: join that network, and turn off *Low Data Mode*.
2. Open both apps. The iPad must show **INTERNET** and the iPhone as connected. If not, try the typed address.
   Its first numbers will differ from home, usually `172.20.10`.

**Adapter**

3. The MX+ connects to one device at a time. On the iPhone, forget it under Settings › Bluetooth, or the iPhone may take
   the connection before the iPad. Close the OBDLink app on every device. Plug in the MX+ and switch the ignition on.
4. Press the button on the MX+, then *Pair adapter* in Canopy (or iPad Settings › Bluetooth).
5. *CAR* should go to **Live**. Start the engine and compare RPM with the dial.

If the adapter shows as connected but not Live, wait 30 s, tap *List accessories*, and stop here: the log then has
what is needed.

**What happens when…** Choose the matching entry under *Mark* **before** each step, then wait 30 s:

6. engine off, then on again;
7. MX+ unplugged, then plugged in again;
8. another app in front for 30 s, then back to Canopy;
9. hotspot off, then on again.

## C. Driving, 15 minutes or more

1. iPhone locked, in its usual place. iPad firmly mounted, Canopy in front.
2. *Mark › Drive starts*, then drive. Include some faster road, so that the car's speed can be compared with GPS.
3. Parked again: *Mark › Drive ends*.

## D. Afterwards

Either connect the iPad to the Mac, or use *Log* in Canopy to send the file.

| Check | Passes when | Result |
|---|---|---|
| The adapter's session opens | *Live* reached | ✅ |
| RPM and speed match the car's dials | Speed may read a little lower than the dial | ✅ dial confirmed by the driver; speed also equals GPS |
| Comes back after engine off/on and unplugging | Without a touch | Engine ✅. Unplugging: only after the iPhone forgot the MX+ |
| Position during the drive | About 1 per second, for 15 minutes, iPhone locked | ✅ 1 per second for 30 minutes, iPhone locked |
| Internet during the drive | *yes* throughout, apart from areas without coverage | ✅ |
| Protocol name and adapter identity | Written in [Vehicle data](05-vehicle-data.md) | ✅ |

## E. Still to repeat

- **Hotspot off and on.** In the first test Canopy Link was stopped at that moment, so its recovery wasn't measured. Check
  that it says *Connected* first, and don't open it again afterwards. The log now also notes when the iPad's Wi-Fi drops
  and returns.
- **Adapter stall.** It can't be provoked. If it happens again, leave the adapter plugged in for a minute: the app should
  reconnect by itself, and the log shows what was received.
