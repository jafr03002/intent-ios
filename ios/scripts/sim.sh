#!/usr/bin/env bash
# Local driver for the Mac connector (run from Git Bash / WSL with gh logged in).
#
#   ios/scripts/sim.sh                         wait for the push-triggered run of HEAD
#   ios/scripts/sim.sh --screens home,log      dispatch a run on the current branch
#   ios/scripts/sim.sh --device "iPhone SE (3rd generation)" --screens home
#   ios/scripts/sim.sh --screens dashboard --scenario calibration   mock fixture scenario
#   ios/scripts/sim.sh --screens program@offline,log@server-error   a scenario per screen
#   ios/scripts/sim.sh --screens home --text largest                Dynamic Type (or a simctl
#                                                                   content_size name)
#   ios/scripts/sim.sh --screens home --contrast                    Increase Contrast on
#   ios/scripts/sim.sh --screens home --mock 0                      real API (sign-in screen)
#   ios/scripts/sim.sh --device "iPhone XR" --ios 17.5 --smoke      older iOS + the tap-through tests
#   ios/scripts/sim.sh --device "iPad (A16)" --runner xcode-27      iPad; iOS 27 needs that runner
#   ios/scripts/sim.sh --device "iPhone XR@17.5; iPad (A16)" ...    several devices on one Mac
#   ios/scripts/sim.sh --run 123456789         just fetch an existing run
#   --out DIR                                  where to download (default ios/out-ci)
#
# The runs live in the public mirror jafr03002/intent-ios (see .github/workflows/
# ios-mirror.yml): a push here is copied there within ~30s, as a commit titled
# "<subject> [src <sha12>]", and that push triggers the simulator run. Dispatched runs can
# go side by side (give each its own --out); sizes.sh does that for devices. Dispatch needs
# the workflow on the mirror's default branch (GitHub rule). Downloads the "ios-sim"
# artifact and prints summary.md.
set -euo pipefail

WORKFLOW="ios-simulator.yml"
REPO="${INTENT_IOS_REPO:-jafr03002/intent-ios}"
ROOT=$(git rev-parse --show-toplevel)
OUT="$ROOT/ios/out-ci"
SCREENS="" DEVICE="" RUN_ID="" SCENARIO="" MOCK="" TEXT="" CONTRAST="" IOS="" RUNNER="" XCODE="" SMOKE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --screens) SCREENS="$2"; shift 2 ;;
    --device)  DEVICE="$2"; shift 2 ;;
    --run)     RUN_ID="$2"; shift 2 ;;
    --scenario) SCENARIO="$2"; shift 2 ;;
    --mock)    MOCK="$2"; shift 2 ;;
    --text)    TEXT="$2"; shift 2 ;;
    --contrast) CONTRAST="+contrast"; shift ;;
    --ios)     IOS="$2"; shift 2 ;;
    --runner)  RUNNER="$2"; shift 2 ;;
    --xcode)   XCODE="$2"; shift 2 ;;
    --smoke)   SMOKE=1; shift ;;
    --out)     OUT="$2"; shift 2 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

[ "$TEXT" = largest ] && TEXT="accessibility-extra-extra-extra-large"
BRANCH=$(git rev-parse --abbrev-ref HEAD)
SHA=$(git rev-parse HEAD)

find_run() { # $1 = event, $2 = what it carries in brackets
  # Push runs are matched by the mirror commit's "[src <sha12>]", dispatched ones by our tag
  # (run-name). The commit's message, not the run's title: GitHub cuts titles at 72 characters.
  gh api "repos/$REPO/actions/workflows/$WORKFLOW/runs?branch=$BRANCH&event=$1&per_page=30" \
    --jq "[.workflow_runs[] | select((if .event == \"push\" then .head_commit.message else .display_title end)
          | contains(\"[$2]\"))] | sort_by(.created_at) | last | .id // empty"
}

if [ -z "$RUN_ID" ]; then
  if [ -n "$SCREENS$DEVICE$SCENARIO$MOCK$TEXT" ]; then
    TAG="run-$(date +%s)-$$-$RANDOM"
    gh workflow run -R "$REPO" "$WORKFLOW" --ref "$BRANCH" -f screens="${SCREENS:-home}" -f device="$DEVICE" \
      -f scenario="${SCENARIO:-default}" -f mock="${MOCK:-1}" -f text_size="$TEXT$CONTRAST" -f tag="$TAG" \
      -f ios="$IOS" -f runner="${RUNNER:-macos-latest}" -f xcode="$XCODE" -f smoke="$SMOKE"
    for _ in $(seq 1 30); do
      RUN_ID=$(find_run workflow_dispatch "$TAG")
      [ -n "$RUN_ID" ] && break
      sleep 3
    done
  else
    if [ "$(git rev-parse "origin/$BRANCH" 2>/dev/null || true)" != "$SHA" ]; then
      echo "HEAD $SHA is not pushed to origin/$BRANCH - push first (or pass --screens to dispatch)." >&2
      exit 2
    fi
    for _ in $(seq 1 60); do # mirror job + trigger take ~1 min
      RUN_ID=$(find_run push "src ${SHA:0:12}"); [ -n "$RUN_ID" ] && break; sleep 3
    done
  fi
  [ -z "$RUN_ID" ] && { echo "no run found for $BRANCH@${SHA:0:7} in $REPO (check the iOS mirror run in this repo)" >&2; exit 1; }
fi

echo "run $RUN_ID: $(gh run view -R "$REPO" "$RUN_ID" --json url --jq .url)"
set +e
gh run watch -R "$REPO" "$RUN_ID" --interval 15 --exit-status > /dev/null
rc=$?
set -e

rm -rf "$OUT" && mkdir -p "$OUT"
if gh run download -R "$REPO" "$RUN_ID" --name ios-sim --dir "$OUT" 2>/dev/null; then
  cat "$OUT/summary.md" 2>/dev/null || true
  echo
  echo "artifact: $OUT"
  ls "$OUT/screens" 2>/dev/null | sed 's/^/  screen: /'
else
  echo "no artifact - job log tail:"
  gh run view -R "$REPO" "$RUN_ID" --log-failed | tail -60
fi
exit $rc
