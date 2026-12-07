#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=en_US.UTF-8
command -v xcodegen >/dev/null || { echo "XcodeGen requis."; exit 1; }
xcodegen generate
available="$(xcrun simctl list devices available -j)"
model="${TARGET_IPHONE_MODEL:-iPhone 18 Pro}"
case "$model" in
  'iPhone 18'|'iPhone 18 Pro'|'iPhone 18 Pro Max') ;;
  *) echo "Modèle hors périmètre : $model"; exit 1;;
esac
export MODEL="$model"
UDID="$(printf '%s' "$available" | python3 -c 'import json,sys,os,re
data=json.load(sys.stdin)["devices"]
for k in sorted(data,key=lambda x:tuple(int(y) for y in re.findall(r"\d+",x)),reverse=True):
    for d in data[k]:
        if d["name"]==os.environ["MODEL"]:
            print(d["udid"]); sys.exit(0)')"
[[ -n "$UDID" ]] || { echo "Simulateur exact indisponible : $model. Aucun modèle de substitution."; xcrun simctl list devices available; exit 1; }
xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100
xcodebuild -project CarnetPrototype.xcodeproj -scheme CarnetPrototype -sdk iphonesimulator -destination "id=$UDID" -derivedDataPath .build CODE_SIGNING_ALLOWED=NO build
app="$(find .build/Build/Products -maxdepth 2 -name CarnetPrototype.app -type d -print -quit)"
mkdir -p Captures
xcrun simctl list devices -j > Captures/simulateurs.json
xcodebuild -version > Captures/xcode.txt
ditto -c -k --keepParent CarnetPrototype.xcodeproj Captures/Carnet-Xcode-projet.zip
xcodebuild -project CarnetPrototype.xcodeproj -scheme CarnetPrototype -destination "id=$UDID" -derivedDataPath .build -parallel-testing-enabled NO -only-testing:CarnetTests -resultBundlePath Captures/Carnet.xcresult CODE_SIGNING_ALLOWED=NO test | tee Captures/tests.log
xcrun simctl ui "$UDID" appearance light
xcrun simctl io "$UDID" recordVideo --codec=h264 --force Captures/Carnet-parcours-iPhone18Pro.mp4 &
REC=$!
trap 'kill -INT "$REC" 2>/dev/null || true; wait "$REC" 2>/dev/null || true' EXIT
xcodebuild -project CarnetPrototype.xcodeproj -scheme CarnetPrototype -destination "id=$UDID" -derivedDataPath .build -parallel-testing-enabled NO -only-testing:CarnetUITests/HandoverJourney -resultBundlePath Captures/Handover-UI.xcresult CODE_SIGNING_ALLOWED=NO test | tee Captures/tests-handover-ui.log || handover_status=$?
kill -INT "$REC" 2>/dev/null || true
wait "$REC" || true
trap - EXIT
xcodebuild -project CarnetPrototype.xcodeproj -scheme CarnetPrototype -destination "id=$UDID" -derivedDataPath .build -parallel-testing-enabled NO -only-testing:CarnetUITests/NativeJourneys -resultBundlePath Captures/Carnet-UI.xcresult CODE_SIGNING_ALLOWED=NO test | tee Captures/tests-ui.log || planning_status=$?
xcrun xcresulttool export attachments --path Captures/Handover-UI.xcresult --output-path Captures/Handover-attachments || true
xcrun simctl install "$UDID" "$app"
for mode in light dark; do
  xcrun simctl ui "$UDID" appearance "$mode"
  for screen in today team planning deliveries arrival rounds export dates events notebook; do
    xcrun simctl launch --terminate-running-process "$UDID" fr.yaroconsulting.carnet.preview -AppleLanguages '(fr)' -AppleLocale fr_FR --screen "$screen"
    sleep 2
    xcrun simctl io "$UDID" screenshot "Captures/${mode}-${screen}.png"
  done
done

if [[ "${handover_status:-0}" != "0" || "${planning_status:-0}" != "0" ]]; then exit 1; fi
