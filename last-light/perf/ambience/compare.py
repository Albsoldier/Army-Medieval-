"""Phase 6C: compares two browser benchmark runs (web-off.json: ?ambience=0, the
game without the ambient sound; web-on.json: with it). Software renderer
(llvmpipe); the audio itself is mixed on the CPU in both."""
import json, os, statistics
here = os.path.dirname(os.path.abspath(__file__))
off = json.load(open(os.path.join(here, "web-off.json")))
on = json.load(open(os.path.join(here, "web-on.json")))
def scenes(d):
    out = {}
    for r in d["results"]:
        if "frame_ms_p50" in r:
            out.setdefault(r["label"], r)
    return out
o, n = scenes(off), scenes(on)
pick = [("Starting village", "village"), ("Village + 30 soldiers", "village_30_soldiers"),
        ("Night village + 30 soldiers", "night_village_30_soldiers"), ("Dense forest", "forest"),
        ("Open countryside", "empty_area"), ("Coastline (sandy shore)", "water_sandy_shore"),
        ("River (shallow channel)", "water_shallow_river"), ("Village, light rain", "weather_light_rain"),
        ("Village, heavy rain", "weather_heavy_rain"), ("Village, storm", "weather_storm"),
        ("Village (winter), snow", "weather_snow"), ("Coast, storm", "weather_storm_coast"),
        ("Dense forest, storm", "weather_storm_forest")]
print("load ms:", off["load_ms"], "->", on["load_ms"])
print("| Scene | Ambience layers playing | Frame p50 ms | p95 ms | Game CPU ms | Draw calls |")
print("|---|---|---|---|---|---|")
p50 = []
for name, k in pick:
    if k not in o or k not in n:
        continue
    a, b = o[k], n[k]
    layers = b.get("ambience_layers", {})
    names = ", ".join(sorted(layers.keys())) if layers else "-"
    p50.append(100.0 * (b["frame_ms_p50"] - a["frame_ms_p50"]) / a["frame_ms_p50"])
    print("| %s | %d (%s) | %.0f -> %.0f | %.0f -> %.0f | %.0f -> %.0f | %d -> %d |" % (
        name, b.get("ambience_playing", 0), names, a["frame_ms_p50"], b["frame_ms_p50"], a["frame_ms_p95"], b["frame_ms_p95"],
        a["cpu_process_ms_avg"], b["cpu_process_ms_avg"], a["draw_calls_avg"], b["draw_calls_avg"]))
print("median p50 change %+.1f%%" % statistics.median(p50))
