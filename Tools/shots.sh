#!/bin/zsh
# 全画面を1枚ずつ撮って並べる。使い方: Tools/shots.sh <シミュレータID> <出力名>
set -e
cd "$(dirname "$0")/../build/shots"
for item in login:11:40 onboarding:11:40 today:11:40 day:12:30 month:11:40 week:11:40 timer:13:30 wrap:22:05; do
  screen=${item%%:*}; now=${item#*:}
  xcrun simctl launch --terminate-running-process $1 com.ryosuketakaoka.MyStudyApp.v2 -demo -screen $screen -now $now > /dev/null
  sleep 8
  xcrun simctl io $1 screenshot --type=png $2-$screen.png > /dev/null 2>&1
done
ffmpeg -loglevel error -y -i $2-login.png -i $2-onboarding.png -i $2-today.png -i $2-day.png -i $2-month.png -i $2-week.png -i $2-timer.png -i $2-wrap.png \
  -filter_complex "[0][1][2][3]hstack=4[a];[4][5][6][7]hstack=4[b];[a][b]vstack,scale=1900:-1" -frames:v 1 $2-all.png
