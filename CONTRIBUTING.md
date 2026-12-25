# Contributing

The most useful contributions now are reports from other cars: open an issue with the form **My car**. How to build and test
is in [Building](docs/10-building.md).

## Never post private data

Logs from a car can contain its **VIN** (which identifies the car) and **positions** (which show where you
live). Before attaching anything to an issue or pull request:

- remove the VIN: 17 characters, also present in raw answers that begin `49 02`;
- remove GPS positions, or the whole track;
- run `scripts/check-private-data.sh` before each commit; it finds most slips, not all;
- don't commit real drives. Only synthetic ones go in `Samples/`.

## Telling us about a car

Useful, and needs no programming: make, model, year, engine and fuel; the list of supported PIDs (the
OBDLink app shows it); anything that reads wrongly. Leave out the VIN.

A **car profile** is one small JSON file; copy one from `Packages/CockpitKit/Sources/Telemetry/Profiles`. Give at most the first
8 characters of the VIN: they name the model, the rest names your car. Required are `id`, `name`
and `vinPrefixes`; without the others the app uses cautious defaults.

## Rules for code

1. **The app never writes to the car.** Changes that clear codes, run tests or send coding commands are not
   accepted.
2. Logic goes in the package with tests; the app stays thin.
3. An alert needs a test where it fires and one where it must not.
4. New text comes in English and Portuguese.
5. A new dependency needs a good reason, discussed first.
6. Say what you tested on: Simulator, iPad, or in a car (which one).

By contributing you agree that your work is published under the [MIT licence](LICENSE).
