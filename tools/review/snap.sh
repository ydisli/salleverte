#!/bin/zsh
# snap.sh <name> <camera> <seconds> [ENV=..]...   Mac view, silent, no window -> build/review/<name>.png
cd "${0:A:h}/../.." && mkdir -p build/review
n=$1; c=$2; t=$3; shift 3
env ROULETTE_DEMO=1 ROULETTE_MUTE=1 ROULETTE_ASSETS=$PWD/Assets ROULETTE_CAMERA=$c ROULETTE_SNAP=$PWD/build/review/$n.png@$t "$@" .build/release/RouletteApp 2>&1 | grep -E "SNAP|gave|rror|atal"
