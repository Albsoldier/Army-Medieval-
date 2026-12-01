"""Phase 5E.2: compares two browser benchmark runs (web-old.json: ?lod=0, the 5E.1 rendering,
web-new.json: the default) scene by scene. Software renderer (llvmpipe) only."""
import json, statistics, sys, os

here = os.path.dirname(os.path.abspath(__file__))
old = json.load(open(os.path.join(here, "web-old.json")))
new = json.load(open(os.path.join(here, "web-new.json")))


def scenes(d):
    out = {}
    for r in d["results"]:
        if "frame_ms_p50" in r:
            out.setdefault(r["label"], r)  # first of a label (village_built repeats)
    return out


o, n = scenes(old), scenes(new)
common = [k for k in o if k in n]
pct = lambda a, b: 100.0 * (b - a) / a if a else 0.0
cols = {"draw": "draw_calls_avg", "tris": "primitives_avg", "p50": "frame_ms_p50", "p95": "frame_ms_p95",
        "cpu": "cpu_process_ms_avg", "rcpu": "render_cpu_ms_avg", "vmem": "video_mem_mb", "tmem": "texture_mem_mb"}
ch = {c: [pct(o[k][f], n[k][f]) for k in common] for c, f in cols.items()}
print("scenes:", len(common), " load ms:", old["load_ms"], "->", new["load_ms"], " webgl:", new["webgl"])
for c in cols:
    v = sorted(ch[c])
    print("%-5s median %+.1f%%  range %+.1f%% .. %+.1f%%" % (c, statistics.median(v), v[0], v[-1]))
pick = [("Starting village", "village"), ("Village + 30 soldiers", "village_30_soldiers"),
        ("Night village + 30 soldiers", "night_village_30_soldiers"), ("Dense forest", "forest"),
        ("Open countryside", "empty_area"), ("Rocky coastline", "rock_shore"), ("River (shallow)", "water_shallow_river"),
        ("Sandy shore", "water_sandy_shore"), ("Ruins and props (old site)", "env_site"), ("Winter (road)", "road_winter"),
        ("Maximum zoom (village)", "village_max_zoom"), ("Maximum zoom (open field)", "field_max_zoom"), ("Minimum zoom (village)", "village_min_zoom"), ("Chunk crossings (travel)", "area_transitions")]
print()
print("| Scene | Draw calls | Triangles | p50 ms | p95 ms | Game CPU ms | Render CPU ms | Video MB | Texture MB |")
print("|---|---|---|---|---|---|---|---|---|")
for name, k in pick:
    if k not in o or k not in n:
        continue
    a, b = o[k], n[k]
    print("| %s | %d → %d (%+.0f%%) | %.2f M → %.2f M | %.0f → %.0f | %.0f → %.0f | %.0f → %.0f | %.1f → %.1f | %.1f → %.1f | %.1f → %.1f |" % (
        name, a["draw_calls_avg"], b["draw_calls_avg"], pct(a["draw_calls_avg"], b["draw_calls_avg"]),
        a["primitives_avg"] / 1e6, b["primitives_avg"] / 1e6, a["frame_ms_p50"], b["frame_ms_p50"],
        a["frame_ms_p95"], b["frame_ms_p95"], a["cpu_process_ms_avg"], b["cpu_process_ms_avg"],
        a["render_cpu_ms_avg"], b["render_cpu_ms_avg"], a["video_mem_mb"], b["video_mem_mb"], a["texture_mem_mb"], b["texture_mem_mb"]))
for d, tag in ((old, "old"), (new, "new")):
    for r in d["results"]:
        if r["label"] == "road_build":
            print(tag, "road build", {k: v for k, v in r.items() if "ms" in k})
