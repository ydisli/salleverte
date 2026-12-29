# Card-rank letters for every video slot: enamel faces in a polished metal rim, one colourway per theme.
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from midnight import *          # metal_cards: the windows polished metal needs to reflect
import studio
studio._SYMBOLS.clear()

WAYS = {   # theme: (rim, face colours for A K Q J 10)
    "midnight": (SILVER, [(0.45, 0.01, 0.02), (0.02, 0.06, 0.32), (0.45, 0.01, 0.02), (0.02, 0.06, 0.32), (0.45, 0.01, 0.02)]),
    "emperor": (SILVER, [(0.42, 0.01, 0.01), (0.012, 0.012, 0.014), (0.42, 0.01, 0.01), (0.012, 0.012, 0.014), (0.42, 0.01, 0.01)]),
    "jewels": (GOLD, [(0.30, 0.01, 0.06), (0.02, 0.05, 0.28), (0.01, 0.18, 0.09), (0.30, 0.01, 0.06), (0.02, 0.05, 0.28)]),
    "pharaoh": (OLD_GOLD, [(0.01, 0.07, 0.30), (0.35, 0.05, 0.01), (0.01, 0.22, 0.24), (0.01, 0.07, 0.30), (0.35, 0.05, 0.01)]),
    "klondike": (BRASS, [(0.30, 0.03, 0.01), (0.01, 0.13, 0.05), (0.30, 0.03, 0.01), (0.01, 0.13, 0.05), (0.30, 0.03, 0.01)]),
    "deepwater": (BRASS, [(0.01, 0.08, 0.16), (0.35, 0.03, 0.01), (0.01, 0.08, 0.16), (0.35, 0.03, 0.01), (0.01, 0.08, 0.16)]),
}
FONT = "/System/Library/Fonts/Supplemental/Rockwell.ttc"
theme = ARGS[0]
rim, colours = WAYS[theme]
for (nm, s), c in zip([("ace", "A"), ("king", "K"), ("queen", "Q"), ("jack", "J"), ("ten", "10")], colours):
    def build(s=s, c=c, nm=nm):
        metal_cards(0.8)
        # the Q's tail folds over itself at the full offset and throws spikes
        o = 0.026 if s == "Q" else 0.075
        text(s, FONT, 2.0, 0.36, 0.075 if s != "Q" else 0.06, rim(), offset=o)
        text(s, FONT, 2.0, 0.10, 0.02, ENAMEL(nm, tuple(v * 0.7 for v in c)), y=-0.16, offset=-0.012)
    symbol(nm, 0.74)(build)
studio.ARGS[:] = ARGS[1:] or ["ace", "king", "queen", "jack", "ten"]
run(theme)
