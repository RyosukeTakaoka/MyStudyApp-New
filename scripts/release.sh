#!/bin/zsh
# アプリを組み立てて TestFlight に送る。
#   scripts/release.sh          組み立てて送る
#   scripts/release.sh --check  準備ができているかだけを確かめる（何も送らない）
#
# 合鍵は scripts/asc-api-key.env から読む。中身は画面にも build/ の記録にも出さない。
set -euo pipefail
cd "$(dirname "$0")/.."

project=PlanShift.xcodeproj
scheme=PlanShift
bundle_id=com.ryosuketakaoka.MyStudyApp.v2
archive=build/PlanShift.xcarchive
env_file=${ASC_ENV_FILE:-scripts/asc-api-key.env}

stop() { print -u2 "止まりました: $1"; exit 1 }

# --- 合鍵 ---
[[ -f $env_file ]] || stop "$env_file がありません。既存アプリの scripts/asc-api-key.env をコピーしてください。"
names=(${(f)"$(sed -nE 's/^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=.*/\2/p' $env_file)"})
source $env_file

# 変数の名前がアプリごとに少しちがっても読めるように、名前の一部で探す
value_of() {
  local name
  for name in $names; do
    if [[ ${name:u} == ${~1} ]]; then print -r -- "${(P)name}"; return; fi
  done
}
issuer=$(value_of '*ISSUER*')
key_id=$(value_of '*KEY_ID*')
key_path=$(value_of '*(PATH|FILE|P8)*')
key_path=${key_path/#\~/$HOME}
[[ -n $issuer && -n $key_id ]] || stop "合鍵のファイルに Key ID か Issuer ID が見つかりません。入っている名前: $names"
[[ -n $key_path ]] || key_path=$HOME/.appstoreconnect/private_keys/AuthKey_$key_id.p8
[[ $key_path == /* ]] || key_path=$PWD/$key_path
[[ -f $key_path ]] || stop "合鍵の本体（.p8 ファイル）が、書いてある場所にありません。"
auth=(-allowProvisioningUpdates -authenticationKeyPath $key_path -authenticationKeyID $key_id -authenticationKeyIssuerID $issuer)

# --- 既存アプリを置きかえないための確認 ---
actual=$(xcodebuild -showBuildSettings -project $project -target PlanShift -configuration Release 2>/dev/null | sed -nE 's/^ *PRODUCT_BUNDLE_IDENTIFIER = //p')
[[ $actual == $bundle_id ]] || stop "バンドル ID が $bundle_id ではなく「$actual」です。"

print "準備はできています（バンドル ID: $actual）"
[[ ${1:-} == --check ]] && exit 0

# --- 組み立てて送る ---
# 同じ番号は2回送れないので、日付と時刻をビルド番号にする
build_number=$(date +%Y%m%d%H%M)
mkdir -p build
rm -rf $archive
print "組み立てています…（ビルド $build_number）"
if ! xcodebuild archive -project $project -scheme $scheme -destination 'generic/platform=iOS' -archivePath $archive \
  CURRENT_PROJECT_VERSION=$build_number $auth > build/archive.log 2>&1; then
  grep -E 'error:' build/archive.log | sort -u
  stop "組み立てに失敗しました。くわしくは build/archive.log"
fi
print "Appleに送っています…"
if ! xcodebuild -exportArchive -archivePath $archive -exportPath build/export -exportOptionsPlist scripts/ExportOptions.plist $auth > build/upload.log 2>&1; then
  grep -E 'error:' build/upload.log | sort -u
  stop "送れませんでした。くわしくは build/upload.log（アプリが App Store Connect に登録されているかも確かめてください）"
fi
print "送りました。10〜30分ほどで TestFlight に出ます。"
