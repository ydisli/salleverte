#!/bin/zsh
# tsnap.sh <name> <camera> <seconds> <WxH> [ENV=..]...   iPad layout with its controls (1376x1032, 1133x744), silent, no window
cd "${0:A:h}/../.." && mkdir -p build/review
O=$PWD/build/review; n=$1; c=$2; t=$3; z=$4; shift 4
rm -f $O/$n.raw.png $O/$n.png
env ROULETTE_TABLET=$z ROULETTE_DEMO=1 ROULETTE_MUTE=1 ROULETTE_ASSETS=$PWD/Assets ROULETTE_CAMERA=$c ROULETTE_SNAP=$O/$n.raw.png@$t ROULETTE_HUD_SNAP=$O/$n.png "$@" .build/release/RouletteApp 2>&1 | grep -E "HUD|gave|rror|atal|warn"
rm -f $O/$n.raw.png
