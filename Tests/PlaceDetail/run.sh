#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
tests=Tests/PlaceDetail
if [[ $# == 1 && $1 == --all ]]; then
  for suite in WalkingGuidance WalkingOrigin ActivityIntegration ActivityNotification; do
    bash "Tests/$suite/run.sh"
  done
elif [[ $# != 0 ]]; then
  echo "사용법: bash $tests/run.sh [--all]" >&2
  exit 2
fi

build=$(mktemp -d)
device=""
cleanup() {
  if [[ -n "$device" ]]; then
    xcrun simctl shutdown "$device" >/dev/null 2>&1 || true
    xcrun simctl delete "$device" || true
  fi
  rm -rf "$build"
}
trap cleanup EXIT

# 개인 서명과 기기 설정은 복사하지 않는다. 앱의 실제 화면과 서비스는 작업 트리에서 읽는다.
app="$build/Routus/Routus"
mkdir -p "$app"
git archive HEAD Routus/Routus.xcodeproj Routus/Routus/Info.plist | tar -x -C "$build"
git ls-files -z -- docs/specs/recommendation-cases.json \
  Routus/Routus/{App,Features,Shared,Services,Resources,Assets.xcassets} \
  Routus/Routus/{AppDelegate.swift,Base.lproj,ko.lproj,Routus.xcdatamodeld} \
  ':!Routus/Routus/Services/Kakao/KakaoAPIKey.swift' | tar -cf - --null -T - | tar -x -C "$build"
cp "$tests"/*.swift "$app/"

# 이미 설치된 의존성이 있으면 같은 버전을 재사용한다.
packages=("$HOME"/Library/Developer/Xcode/DerivedData/Routus-*/SourcePackages)
options=(-disableAutomaticPackageResolution)
if [[ -d "${packages[0]}" ]]; then
  options+=(-clonedSourcePackagesDirPath "${packages[0]}" -skipPackageUpdates)
fi
xcodebuild -quiet -project "$build/Routus/Routus.xcodeproj" -scheme Routus \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$build/derived" \
  "${options[@]}" CODE_SIGNING_ALLOWED=NO build

device=$(xcrun simctl create "Routus-Detail-$$" "${DEVICE_TYPE:-iPhone 17}" \
  ${IOS_RUNTIME:+"$IOS_RUNTIME"})
xcrun simctl boot "$device"
bundle="$build/derived/Build/Products/Debug-iphonesimulator/Routus.app"
identifier=$(plutil -extract CFBundleIdentifier raw -o - "$bundle/Info.plist")
xcrun simctl install "$device" "$bundle"
xcrun simctl launch "$device" "$identifier"
report="$(xcrun simctl get_app_container "$device" "$identifier" data)/Documents/detail.txt"
for ((i=0; i<100; i++)); do
  if [[ -f "$report" ]] && grep -q '^DONE' "$report"; then
    cat "$report"
    if grep -q '^FAIL' "$report"; then exit 1; fi
    exit 0
  fi
  sleep 1
done
if [[ -f "$report" ]]; then cat "$report"; fi
echo "상세 검사 시간 초과" >&2
exit 1
