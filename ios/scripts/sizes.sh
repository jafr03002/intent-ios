#!/usr/bin/env bash
# Every main screen on every kind of iPhone Intent supports, plus the largest text size with
# Increase Contrast on.
# Run it before a release, or after changing a layout, and look at each picture.
#
#   ios/scripts/sizes.sh                      the main screens
#   ios/scripts/sizes.sh home,paywall-c       just these
#
# Starts one CI run per row below (HEAD must be pushed), at most three at a time so other
# work still gets a Mac, and downloads them to ios/out-ci/<name>/screens/.
set -uo pipefail

SCREENS="${1:-dashboard,dashboard-bottom,program,start,log-midsession,log-finish,calendar,progress,checkin-step2,checkin-text,first-checkin-length,nutrition,settings,onboarding-goal,onboarding-details,onboarding-deck-program,paywall-c,legal-accept}"
HERE=$(cd "$(dirname "$0")" && pwd)
OUT="$HERE/../out-ci"
mkdir -p "$OUT"

pids=() names=()
capture() { # name, then sim.sh arguments
  local name="$1"; shift
  while [ "$(jobs -rp | wc -l)" -ge 3 ]; do sleep 15; done
  bash "$HERE/sim.sh" --screens "$SCREENS" --out "$OUT/$name" "$@" > "$OUT/$name.txt" 2>&1 &
  pids+=($!); names+=("$name")
}

capture small    --device "iPhone SE (3rd generation)"
capture standard --device "iPhone 17"
capture large    --device "iPhone 17 Pro Max"
capture text     --device "iPhone 17" --text largest --contrast

rc=0
for i in "${!pids[@]}"; do
  if wait "${pids[$i]}"; then echo "${names[$i]}: ok -> $OUT/${names[$i]}/screens"
  else echo "${names[$i]}: FAILED, see $OUT/${names[$i]}.txt"; rc=1; fi
done
exit $rc
