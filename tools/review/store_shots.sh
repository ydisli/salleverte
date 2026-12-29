#!/bin/zsh
# store_shots.sh   App Store screenshots from the app itself, silent: build/store/ipad (2752 x 2064, the 13-inch iPad)
#                  and build/store/mac (2880 x 1800). English number format whatever the Mac's region.
cd "${0:A:h}/../.." && O=$PWD/build/store && mkdir -p $O/ipad $O/mac
shot() {   # shot <device> <name> <camera> <seconds> [ENV=..]...
  local d=$1 n=$2 c=$3 t=$4; shift 4
  local size=(ROULETTE_SIZE=1440x900); [[ $d == ipad ]] && size=(ROULETTE_TABLET=1376x1032)
  rm -f $O/$d/$n.raw.png
  env ROULETTE_DEMO=1 ROULETTE_MUTE=1 ROULETTE_ASSETS=$PWD/Assets ROULETTE_CAMERA=$c ROULETTE_SCALE=2 $size \
    ROULETTE_SNAP=$O/$d/$n.raw.png@$t ROULETTE_HUD_SNAP=$O/$d/$n.png "$@" .build/release/RouletteApp -AppleLocale en_US -AppleLanguages '(en)' 2>&1 | grep -E "rror|atal"
  rm -f $O/$d/$n.raw.png
}
for d in ipad mac; do
  shot $d 1_lobby lobby 3 ROULETTE_LOBBY_TAB=tables
  shot $d 2_roulette betting 4
  shot $d 3_blackjack blackjack 6 ROULETTE_BJ_DEMO=stand
  shot $d 4_machines lobby 3 ROULETTE_LOBBY_TAB=video
  shot $d 5_coupe emperor 3
  shot $d 6_holdem holdem 6 ROULETTE_HOLDEM_DEMO=showdown
  shot $d 7_craps craps 6 ROULETTE_CRAPS_DEMO=point
  shot $d 8_poker lobby 3 ROULETTE_LOBBY_TAB=poker
done
ls -1 $O/ipad $O/mac
