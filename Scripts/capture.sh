#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=en_US.UTF-8
test -f ShiftBrief.xcodeproj/project.pbxproj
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
xcodebuild -project ShiftBrief.xcodeproj -scheme ShiftBrief -sdk iphonesimulator -destination "id=$UDID" -derivedDataPath .build CODE_SIGNING_ALLOWED=NO build
app="$(find .build/Build/Products -maxdepth 2 -name CarnetPrototype.app -type d -print -quit)"
mkdir -p Captures
xcrun simctl list devices -j > Captures/simulateurs.json
xcodebuild -version > Captures/xcode.txt
ditto -c -k --keepParent ShiftBrief.xcodeproj Captures/Carnet-Xcode-projet.zip
scenario="${CAPTURE_SCENARIO:-all}"
if [[ "$scenario" == releve || "$scenario" == all ]]; then
  xcodebuild -project ShiftBrief.xcodeproj -scheme ShiftBrief -destination "id=$UDID" -derivedDataPath .build -parallel-testing-enabled NO -only-testing:CarnetTests -resultBundlePath Captures/Carnet.xcresult CODE_SIGNING_ALLOWED=NO test | tee Captures/tests.log
fi
xcrun simctl ui "$UDID" appearance light
stop_recording() {
  if [[ -n "${REC:-}" ]]; then
    kill -INT "$REC" 2>/dev/null || true
    wait "$REC" || true
    REC=""
  fi
}
trap stop_recording EXIT
record_suite() {
  local suite="$1" video="$2" result="$3" log="$4" status=0
  xcrun simctl io "$UDID" recordVideo --codec=h264 --force "Captures/$video" &
  REC=$!
  xcodebuild -project ShiftBrief.xcodeproj -scheme ShiftBrief -destination "id=$UDID" -derivedDataPath .build -parallel-testing-enabled NO -only-testing:"$suite" -resultBundlePath "Captures/$result" CODE_SIGNING_ALLOWED=NO test | tee "Captures/$log" || status=$?
  stop_recording
  return "$status"
}
capture_status=0
if [[ "$scenario" == releve || "$scenario" == all ]]; then
  record_suite CarnetUITests/HandoverJourney ShiftBrief-releve-iPhone18Pro.mp4 Handover-UI.xcresult tests-handover-ui.log || capture_status=1
fi
if [[ "$scenario" == livraisons || "$scenario" == all ]]; then
  record_suite CarnetUITests/NativeJourneys/testTruckConfirmationAndAgendaSurviveRelaunch ShiftBrief-livraisons-iPhone18Pro.mp4 Livraisons-UI.xcresult tests-livraisons.log || capture_status=1
fi
if [[ "$scenario" == quotidien || "$scenario" == all ]]; then
  record_suite CarnetUITests/NativeJourneys/testRoundCreatesBothExportPreviewsWithoutSharing ShiftBrief-rondes-iPhone18Pro.mp4 Rondes-UI.xcresult tests-rondes.log || capture_status=1
  record_suite CarnetUITests/NativeJourneys/testNotebookKeepsPrivateNotesAndInterviewSeparateFromTeam ShiftBrief-carnet-iPhone18Pro.mp4 Carnet-UI.xcresult tests-carnet.log || capture_status=1
  record_suite CarnetUITests/NativeJourneys/testPersonalTaskAndManualSchedulePersistAcrossRelaunch ShiftBrief-planning-iPhone18Pro.mp4 Planning-UI.xcresult tests-planning.log || capture_status=1
fi
trap - EXIT
if [[ "$scenario" != releve && "$scenario" != all ]]; then
  exit "$capture_status"
fi
xcrun xcresulttool export attachments --path Captures/Handover-UI.xcresult --output-path Captures/Handover-attachments || true
xcrun simctl install "$UDID" "$app"
for mode in light dark; do
  xcrun simctl ui "$UDID" appearance "$mode"
  for screen in today team planning deliveries arrival rounds export dates events notebook; do
    xcrun simctl launch --terminate-running-process "$UDID" fr.yaroconsulting.shiftbrief -AppleLanguages '(fr)' -AppleLocale fr_FR --screen "$screen"
    sleep 2
    xcrun simctl io "$UDID" screenshot "Captures/${mode}-${screen}.png"
  done
done

exit "$capture_status"
