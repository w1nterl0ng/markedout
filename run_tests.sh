#!/bin/zsh
set -eu
cd "${0:A:h}"
for song in song_01 song_02; do
    file="$HOME/Downloads/$song.wav"
    .venv/bin/python -I launch.py analyse "$file" "results/$song.json" 0
    .venv/bin/python -I launch.py export "$file" "results/$song.json" "results/$song.gp"
done
.venv/bin/python -I launch.py analyse ../work/bb/live.wav comparison.json 0
.venv/bin/python verify.py
