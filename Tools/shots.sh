#!/bin/zsh
# 全画面を1枚ずつ撮って並べる。使い方: Tools/shots.sh <シミュレータID> <出力名> <light か dark>
set -e
mkdir -p "$(dirname "$0")/../build/shots"
cd "$(dirname "$0")/../build/shots"
for item in login:11:40 onboarding:11:40 today:13:40 day:12:30 month:11:40 review:15:10 week:11:40 reviewMonth:11:40 timer:13:30 wrap:22:05; do
  screen=${item%%:*}; now=${item#*:}
  xcrun simctl launch --terminate-running-process $1 com.ryosuketakaoka.MyStudyApp.v2 -demo -screen $screen -now $now -appearance $3 > /dev/null
  sleep 8
  xcrun simctl io $1 screenshot --type=png $2-$screen.png > /dev/null 2>&1
done
ffmpeg -loglevel error -y -i $2-login.png -i $2-onboarding.png -i $2-today.png -i $2-day.png -i $2-month.png -i $2-review.png -i $2-week.png -i $2-reviewMonth.png -i $2-timer.png -i $2-wrap.png \
  -filter_complex "[0][1][2][3][4]hstack=5[a];[5][6][7][8][9]hstack=5[b];[a][b]vstack,scale=1950:-1" -frames:v 1 $2-all.png
