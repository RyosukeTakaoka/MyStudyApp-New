#!/bin/zsh
# 全画面を1枚ずつ撮って並べる。使い方: Tools/shots.sh <シミュレータID> <出力名> <light か dark>
set -e
mkdir -p "$(dirname "$0")/../build/shots"
cd "$(dirname "$0")/../build/shots"
# 4枚×4段で並べる。画面を足す時は、下の ffmpeg の数も合わせる
inputs=()
for item in login:11:40 onboarding:11:40 guide:11:40 today:13:40 \
  timer:13:30 timers:13:50 day:12:30 short:12:30 \
  month:11:40 review:15:10 week:11:40 task:11:40 \
  reviewMonth:11:40 settings:11:40 widgets:13:50 wrap:22:05; do
  screen=${item%%:*}; now=${item#*:}
  xcrun simctl launch --terminate-running-process $1 com.ryosuketakaoka.MyStudyApp.v2 -demo -screen $screen -now $now -appearance $3 > /dev/null
  sleep 8
  xcrun simctl io $1 screenshot --type=png $2-$screen.png > /dev/null 2>&1
  inputs+=(-i $2-$screen.png)
done
ffmpeg -loglevel error -y $inputs \
  -filter_complex "[0][1][2][3]hstack=4[a];[4][5][6][7]hstack=4[b];[8][9][10][11]hstack=4[c];[12][13][14][15]hstack=4[d];[a][b][c][d]vstack=4,scale=1560:-1" -frames:v 1 $2-all.png
