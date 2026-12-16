#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${REPO_ROOT}/scripts/setup-env.sh"
cd "${REPO_ROOT}"

./scripts/check-fmt.sh
./scripts/check-canvas-coverage.sh

native_check_pkgs=(
  UiHost
  HostDriverCore
  UiGuest
  UiCanvasWebGPU
  HostTesting
  HostMotionCommon
  HostMotionSampler
  HostMotionGtk
  HostUIKit
  HostAndroid
  HostMotionAndroid
  HostSegoeIcons
  HostWinUI3
  HostMotionWinUI3
  HostWebGPU
  HostSsr
)
if [[ "$(uname -s)" == "Darwin" ]]; then
  native_check_pkgs+=(HostAppleCg HostAppKit HostAppKitTesting HostMotionAppKit HostMotionUIKit)
else
  native_check_pkgs+=(HostGtk)
fi

echo "==> [check] native (MBT_TARGET=macos)"
MBT_TARGET=macos moon check --deny-warn --target native "${native_check_pkgs[@]}"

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
MBT_TARGET=js moon check --deny-warn --target js \
  UiHost HostDriverCore UiGuest UiCanvasWebGPU \
  HostTesting HostDom HostSsr HostWebGPUDom HostMotionCommon HostMotionDom HostMotionSampler HostSegoeIcons

native_pkgs=(
  UiHost
  HostDriverCore
  UiGuest
  UiCanvasWebGPU
  HostTesting
  HostMotionCommon
  HostMotionSampler
  HostMotionGtk
  HostUIKit
  HostAndroid
  HostMotionAndroid
  HostSegoeIcons
  HostWinUI3
  HostMotionWinUI3
  HostWebGPU
  HostSsr
)
if [[ "$(uname -s)" == "Darwin" ]]; then
  native_pkgs+=(HostAppleCg HostAppKit HostAppKitTesting HostMotionAppKit HostMotionUIKit)
else
  native_pkgs+=(HostGtk)
fi

echo "==> [test] native debug"
MBT_TARGET=macos moon test --target native "${native_pkgs[@]}"

echo "==> [test] js debug"
MBT_TARGET=js moon test --target js UiHost HostDriverCore UiGuest UiCanvasWebGPU HostTesting HostDom HostSsr HostWebGPUDom HostMotionCommon HostMotionDom HostMotionSampler HostSegoeIcons

echo "ui-host ci: PASS"
