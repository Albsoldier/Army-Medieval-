"""Phase 6A: compares two browser benchmark runs (web-off.json: ?weather=0, the
game without weather; web-on.json: with it). Software renderer (llvmpipe) only."""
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
print("load ms:", off["load_ms"], "->", on["load_ms"], " webgl:", on["webgl"])
print("| Scene | Weather | Particles | Draw calls | Triangles | p50 ms | p95 ms | Game CPU ms | Video MB | Texture MB |")
print("|---|---|---|---|---|---|---|---|---|---|")
for k in n:
    if k not in o:
        continue
    a, b = o[k], n[k]
    p = b.get("particles", {})
    pc = (p.get("rain", 0) or 0) + (p.get("snow", 0) or 0)
    print("| %s | %s | %d | %d -> %d | %.2f M -> %.2f M | %.0f -> %.0f | %.0f -> %.0f | %.0f -> %.0f | %.1f -> %.1f | %.1f -> %.1f |" % (
        k, b.get("weather", "?"), pc, a["draw_calls_avg"], b["draw_calls_avg"], a["primitives_avg"] / 1e6, b["primitives_avg"] / 1e6,
        a["frame_ms_p50"], b["frame_ms_p50"], a["frame_ms_p95"], b["frame_ms_p95"], a["cpu_process_ms_avg"], b["cpu_process_ms_avg"],
        a["video_mem_mb"], b["video_mem_mb"], a["texture_mem_mb"], b["texture_mem_mb"]))
