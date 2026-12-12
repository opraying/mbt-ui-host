#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${REPO_ROOT}/scripts/setup-env.sh"
cd "${REPO_ROOT}"

./scripts/check-fmt.sh

echo "==> [check] native (MBT_TARGET=macos)"
MBT_TARGET=macos moon check --deny-warn --target native

if [[ "$(uname -s)" == "Darwin" ]]; then
  apple_cc="${APPLE_CC:-${REPO_ROOT}/../mbt-objc2/scripts/apple-cc/cc}"
  echo "==> [check] ios-sim (HostUIKit, HostMotionUIKit)"
  if [[ -x "${apple_cc}" ]]; then
    MOON_CC="${apple_cc}" OBJC2_TARGET=ios-sim MBT_TARGET=ios-sim \
      moon check --deny-warn --target native HostUIKit HostMotionUIKit --target-dir "${REPO_ROOT}/_build/ios-sim"
  else
    OBJC2_TARGET=ios-sim MBT_TARGET=ios-sim \
      moon check --deny-warn --target native HostUIKit HostMotionUIKit --target-dir "${REPO_ROOT}/_build/ios-sim"
  fi
fi

echo "==> [check] js (MBT_TARGET=js)"
MBT_TARGET=js moon check --deny-warn --target js

native_pkgs=(
  UiHostCore
  UiHost
  UiGuest
  HostTesting
  HostMotionCommon
  HostMotionSampler
  HostUIKit
  HostAndroid
  HostWin32
)
if [[ "$(uname -s)" == "Darwin" ]]; then
  native_pkgs+=(HostAppKit HostMotionAppKit HostMotionUIKit)
else
  native_pkgs+=(HostGtk HostMotionGtk)
fi

echo "==> [test] native debug"
MBT_TARGET=macos moon test --target native "${native_pkgs[@]}"

echo "==> [test] js debug"
MBT_TARGET=js moon test --target js UiHostCore UiHost UiGuest HostTesting HostDom HostWebGPUDom HostMotionCommon HostMotionDom HostMotionSampler

echo "ui-host ci: PASS"
