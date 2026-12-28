#!/usr/bin/env bash
# Runs simulator-run.sh once per device on the same Mac (one build, shared), from ios/.
# DEVICE="iPhone XR@17.5; iPad (A16)" -> out/iphone-xr-17-5/, out/ipad-a16/, and one
# out/summary.md. A single device (or none) keeps the plain out/ layout.
set -uo pipefail

if [[ "${DEVICE:-}" != *";"* ]]; then
  [[ "${DEVICE:-}" == *"@"* ]] && export IOS="${DEVICE##*@}" DEVICE="${DEVICE%@*}"
  exec bash scripts/ci/simulator-run.sh
fi

rm -rf out && mkdir -p out
status=0 default_ios="${IOS:-}"
IFS=';' read -ra ALL <<< "$DEVICE"
for item in "${ALL[@]}"; do
  item=$(echo "$item" | xargs)
  [ -z "$item" ] && continue
  name="${item%@*}" ios="$default_ios"
  [ "$name" != "$item" ] && ios="${item##*@}"
  slug=$(echo "$item" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-|-$//g')
  echo "=== $item -> out/$slug"
  DEVICE="$name" IOS="$ios" OUT="out/$slug" bash scripts/ci/simulator-run.sh || status=1
  { echo; echo "## $item (out/$slug)"; tail -n +2 "out/$slug/summary.md"; } >> out/summary.md
  xcrun simctl shutdown all || true
done
exit $status
