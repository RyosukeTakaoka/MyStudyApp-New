#!/bin/zsh
# 操作テストを動かして写真を取り出す。使い方: Tools/uitest.sh <シミュレータID> <写真の置き場所名> <テスト名...>
cd "$(dirname "$0")/.."
device=$1; name=$2; shift 2
only=(); for t in $@; do only+=(-only-testing:PlanShiftUITests/MainFlowUITests/$t); done
rm -rf build/$name.xcresult build/$name
xcrun simctl terminate $device com.ryosuketakaoka.MyStudyApp.v2 2>/dev/null
perl -e 'alarm 400; exec @ARGV' xcodebuild test -project PlanShift.xcodeproj -scheme PlanShift -destination "platform=iOS Simulator,id=$device" \
  -derivedDataPath build -resultBundlePath build/$name.xcresult -parallel-testing-enabled NO $only > build/$name.log 2>&1
grep -E "Test Case.*(passed|failed)|error:|\*\* " build/$name.log | cut -c1-300
[ -f build/$name.xcresult/Info.plist ] || { echo "途中で止まりました"; grep -v CoreData build/$name.log | tail -5 | cut -c1-200; exit 1; }
xcrun xcresulttool export attachments --path build/$name.xcresult --output-path build/$name > /dev/null
python3 - "$PWD/build/$name/" <<'PY'
import json, shutil, sys
d = sys.argv[1]
for t in json.load(open(d + 'manifest.json')):
    for a in t['attachments']:
        n = a['suggestedHumanReadableName'].split('_')[0]
        if a['exportedFileName'].endswith('.png'): shutil.move(d + a['exportedFileName'], d + n + '.png'); print(n)
PY
