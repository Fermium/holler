#!/bin/sh
# Mix the music under a rendered video. The picture is copied, only the audio is rebuilt.
# Usage: ./mix-music.sh rendered.mp4 "rendered (music).mp4"
# Music at half volume: fades in over 0.3s, out from 26.8s to 27.2s while the app
# speaks, back in from 33.2s to 33.8s, and fades out from 43.4s to the end.
set -eu
if [ $# -ne 2 ]; then echo "usage: $0 input.mp4 output.mp4" >&2; exit 2; fi
music="$(dirname "$0")/music/holler.mp3"
ffmpeg -hide_banner -loglevel error -i "$1" -i "$music" -filter_complex \
"[1:a]aresample=48000,asetnsamples=256,volume=eval=frame:volume='0.5*clip(t/0.3,0,1)*clip(max((27.2-t)/0.4,(t-33.2)/0.6),0,1)*clip((45-t)/1.6,0,1)'[m];[0:a][m]amix=inputs=2:duration=first:normalize=0[a]" \
-map 0:v -map "[a]" -c:v copy -c:a aac -b:a 192k -movflags +faststart "$2"
