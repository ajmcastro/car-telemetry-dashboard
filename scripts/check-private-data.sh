#!/bin/bash
# Looks for what must never be published: VINs, positions, team IDs, signing files, logs of real drives.
# Checks the files git would commit. Run it before each commit; GitHub runs it on every push.
cd "$(dirname "$0")/.." || exit 2
found=0
report() { echo "✘ $1"; echo "$2" | sed 's/^/    /'; found=1; }
files() { git ls-files -z --cached --others --exclude-standard; }

# 17 characters of a VIN with at least 5 digits, except the obviously made-up ones. Project files use long hex IDs.
hits=$(files | grep -zv 'project.pbxproj$' | xargs -0 grep -InoE '\b[A-HJ-NPR-Z0-9]{17}\b' 2>/dev/null | grep -v TESTCAR \
  | awk -F: '{ v = $3; if (gsub(/[0-9]/, "", v) >= 5 && $3 ~ /[A-Z]/) print $1 ":" $2 }')
[ -n "$hits" ] && report "looks like a VIN" "$hits"

# The raw answer that carries a VIN.
hits=$(files | grep -zv 'Tests/' | xargs -0 grep -InoE '49 ?02 ?01( ?[0-9A-F]{2}){6,}' 2>/dev/null | cut -d: -f1,2)
[ -n "$hits" ] && report "raw answer with a VIN" "$hits"

# Two numbers with 5 or more decimals next to each other are a position.
hits=$(files | grep -zvE '\.svg$|Tests/' | xargs -0 grep -InoE -- '-?[0-9]{1,3}\.[0-9]{5,}[^0-9A-Za-z]{1,12}-?[0-9]{1,3}\.[0-9]{5,}' 2>/dev/null | cut -d: -f1,2)
[ -n "$hits" ] && report "looks like a position" "$hits"

hits=$(files | xargs -0 grep -InE 'DEVELOPMENT_TEAM *= *"?[A-Z0-9]{10}' 2>/dev/null | grep -v YOURTEAMID | cut -d: -f1,2)
[ -n "$hits" ] && report "Apple team ID" "$hits"

hits=$(files | tr '\0' '\n' | grep -E 'Signing\.local\.xcconfig$|\.(dlg|gpx|sqlite|log|mobileprovision|p12)$')
[ -n "$hits" ] && report "file that must stay private" "$hits"

[ $found = 0 ] && echo "✔ no private data found"
exit $found
