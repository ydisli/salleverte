#!/usr/bin/env python3
# Writes one camera per machine into Assets/scene_spec.json from the cabinets' views in Assets/machines.json.
import json, os
R = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "Assets")
m, s = json.load(open(f"{R}/machines.json")), json.load(open(f"{R}/scene_spec.json"))
x, z = m["stage"]["x"], m["stage"]["z"]
for old in ("slots", "vintage", "videoslot", "vpoker"): s["cameras"].pop(old, None)
for old in ("slot", "machines"): s.pop(old, None)
for q in m["machines"]:
    c = m["cabinets"][q["cabinet"]]; k = c["camera"]; y = c["height"]
    s["cameras"][q["id"]] = {"position": [round(x - k["away"], 4), round(y + k["up"], 4), z], "target": [x, round(y + k["look"], 4), z],
                             "focalLengthMM": k["mm"], "sensorWidthMM": 36.0, "fStop": k["f"], "focusDistance": k["away"], "exposure": 1.25,
                             "hide": m.get("hideAtStage", [])}
json.dump(s, open(f"{R}/scene_spec.json", "w"), indent=1)
