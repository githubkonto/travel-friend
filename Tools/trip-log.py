#!/usr/bin/env python3
"""Fetches trip logs from a connected iPhone and summarises them.

  Tools/trip-log.py              fetch from the phone, then summarise the newest trip
  Tools/trip-log.py --list       fetch, then list the trips
  Tools/trip-log.py FILE ...     summarise files already here, without a phone

The logs are saved in TripLogs/, which git ignores: they hold the whole journey. The summary has no positions,
unless --places is added.
"""
import argparse, json, subprocess, sys, tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SAVED = ROOT / "TripLogs"
APP = "se.travelfriend.app"


def fetch():
    with tempfile.TemporaryDirectory() as folder:
        answer = Path(folder) / "devices.json"
        subprocess.run(["xcrun", "devicectl", "list", "devices", "--json-output", str(answer)], capture_output=True, check=True)
        phones = [d for d in json.loads(answer.read_text())["result"]["devices"]
                  if d["hardwareProperties"].get("deviceType") == "iPhone" and d["hardwareProperties"].get("reality") == "physical"
                  and d["connectionProperties"].get("pairingState") == "paired"]
    if not phones:
        sys.exit("No iPhone found. Connect it with the cable and unlock it.")
    SAVED.mkdir(exist_ok=True)
    for phone in phones:
        result = subprocess.run(["xcrun", "devicectl", "device", "copy", "from", "--device", phone["identifier"], "--domain-type", "appDataContainer",
                                 "--domain-identifier", APP, "--source", "Library/Application Support/TripLog", "--destination", str(SAVED)],
                                capture_output=True, text=True)
        if result.returncode == 0:
            return
    sys.exit("Could not fetch the logs. Is the phone unlocked, and has a trip been made with this version?\n" + result.stderr.strip()[-600:])


def read(path):
    lines = []
    for line in path.read_text().splitlines():
        try: lines.append(json.loads(line))
        except ValueError: pass  # cut off when the app stopped
    return lines


def clock(seconds):
    seconds = int(seconds)
    return f"{seconds // 3600}:{seconds % 3600 // 60:02}:{seconds % 60:02}"


def middle(values, share=0.5):
    values = sorted(values)
    return values[min(int(len(values) * share), len(values) - 1)] if values else None


def of(lines, *events): return [l for l in lines if l["e"] in events]


def battery(health, out):
    known = [h for h in health if h.get("battery") is not None]
    if not known: return out("Battery: not reported (simulator?)")
    out(f"Battery: {known[0]['battery']} % to {known[-1]['battery']} %, power {', '.join(sorted({h['power'] for h in known}))}")
    # Drain only says something while the phone is not charging. The system may round the level to 5 %.
    drained = seconds = 0
    for a, b in zip(known, known[1:]):
        if a["power"] == b["power"] == "unplugged":
            drained += a["battery"] - b["battery"]; seconds += b["t"] - a["t"]
    if seconds >= 1200: out(f"  unplugged for {clock(seconds)}: {drained} %, or {drained / seconds * 3600:.0f} % an hour")
    elif seconds: out(f"  unplugged for only {clock(seconds)}, too short to judge")


def summarise(path, places):
    lines = read(path)
    if not lines or lines[0]["e"] != "start": return print(f"{path.name}: empty or broken")
    out, start = print, lines[0]
    length = lines[-1]["t"]
    phases = of(lines, "phase")
    ended = phases and phases[-1]["to"] == "home"
    out(f"== {path.name}")
    out(f"{start.get('phone')}, iOS {start.get('ios')}, app built {start.get('built')}, settings {json.dumps(start.get('settings'), ensure_ascii=False)}")
    out(f"Length {clock(length)}: " + ", ".join(f"{p['to']} at {clock(p['t'])}" for p in phases))
    if not ended: out("!! The log stops without the trip being ended: still running, or the app was closed or crashed")

    health = of(lines, "health")
    out("\n-- Phone"); battery(health, out)
    if len(health) > 1:
        loads = [((b["cpu"] - a["cpu"]) / (b["t"] - a["t"]) * 100, b) for a, b in zip(health, health[1:]) if b["t"] - a["t"] > 5]
        for active, name in ((True, "on screen"), (False, "in background")):
            values = [v for v, h in loads if h["active"] == active]
            if values: out(f"Processor {name}: {sum(values) / len(values):.0f} % on average, {max(values):.0f} % at most (100 % is one core)")
        out(f"Memory: {health[0].get('mb')} MB at first, {max(h.get('mb') or 0 for h in health)} MB at most, {health[-1].get('mb')} MB last")
        heat = {h["heat"] for h in health}
        out(f"Heat: {', '.join(sorted(heat))}. Low power mode: {'yes' if any(h['saving'] for h in health) else 'no'}. Screen light {middle([h['light'] for h in health if h.get('light') is not None])}")
    stalls = of(lines, "stall")
    out(f"Hangs over 0.25 s: {len(stalls)}" + (f", longest {max(s['ms'] for s in stalls)} ms; " + ", ".join(f"{clock(s['t'])} {s['ms']} ms" for s in sorted(stalls, key=lambda s: -s['ms'])[:8]) if stalls else ""))
    if of(lines, "memoryWarning"): out(f"!! Memory warnings: {len(of(lines, 'memoryWarning'))}")
    out(f"In background {len(of(lines, 'background'))} times")
    out("Connection: " + ", ".join(f"{clock(n['t'])} {n['kind']}" for n in of(lines, "net")))

    drive = next((p["t"] for p in phases if p["to"] in ("driving", "exploring")), None)
    moving = [p for p in of(lines, "pos") if drive is not None and p["t"] >= drive]
    out("\n-- Navigation")
    for p in of(lines, "planned"): out(f"{clock(p['t'])} planned in {p['ms']} ms: km {p['km']}, min {p['min']}, stops {p['stops']}")
    for p in of(lines, "planFailed", "addFailed"): out(f"!! {clock(p['t'])} {p['e']}: {p['error']}")
    if moving:
        gaps = [(b["t"] - a["t"], a["t"]) for a, b in zip(moving, moving[1:]) if b["t"] - a["t"] > 4]
        accuracy = [p["acc"] for p in moving if "acc" in p]
        out(f"Positions: {len(moving)}, gaps over 4 s: {len(gaps)}" + (", longest " + ", ".join(f"{g:.0f} s at {clock(t)}" for g, t in sorted(gaps, reverse=True)[:5]) if gaps else ""))
        if accuracy: out(f"Accuracy: {middle(accuracy):.0f} m typical, {middle(accuracy, .95):.0f} m at worst (95 %)")
        limited = [p for p in moving if p.get("limit")]
        out(f"Top speed {max(p['kmh'] for p in moving):.0f} km/h. Speed limit known {len(limited) * 100 // len(moving)} % of the time, road name {sum('road' in p for p in moving) * 100 // len(moving)} %")
    nav = of(lines, "nav")
    if nav:
        arrived = next((p["t"] for p in phases if p["to"] == "arrived"), None)
        out(f"Expected {clock(nav[0]['leftS'])} for {nav[0]['leftKm']} km, " + (f"arrived after {clock(arrived - nav[0]['t'])}" if arrived else f"{nav[-1]['leftKm']} km left at the end"))
    for l in of(lines, "offRoute", "route", "oldRoute"):
        if l["e"] == "oldRoute": out(f"{clock(l['t'])} Mapbox put back the old route, ignored")
        elif l["e"] == "offRoute": out(f"{clock(l['t'])} left the route")
        elif "offRouteFor" in l: out(f"{clock(l['t'])} new route after {l['offRouteFor']} s, {l['km']} km")
    said = of(lines, "said")
    kinds = {k: sum(s["kind"] == k for s in said) for k in ("turn", "warning", "suggestion")}
    out(f"Said: {kinds}, interrupted by a turn: {sum(s['interrupted'] for s in said)}, through {', '.join(sorted({o for s in said for o in s['out']})) or 'nothing'}")
    for a in of(lines, "audioFailed"): out(f"!! {clock(a['t'])} sound failed: {a['error']}")
    out(f"Map moved by hand {sum(m['moved'] for m in of(lines, 'mapMoved'))} times")

    out("\n-- Suggestions and warnings")
    for l in of(lines, "suggested", "accepted", "suggestionClosed", "suggestionExpired", "speedCamera", "signal", "notice", "noticeGone", "noticeClosed", "notified", "reachedStop", "parked",
                "pause", "pauseAccepted", "pauseClosed", "pauseTooFar", "border", "borderHidden", "details"):
        at, e = clock(l["t"]), l["e"]
        turn = f", next turn in {l['turnS']:.0f} s" if "turnS" in l else ""
        if e == "suggested": out(f"{at} suggested {l['name'] if places else l['id']}: {l['m'] / 1000:.1f} km and {l['s'] / 60:.1f} min ahead, detour {l['detourS'] / 60:.0f} min{'' if l['exact'] else ' (estimate)'}{turn}")
        elif e == "speedCamera": out(f"{at} speed camera {l['m']:.0f} m ahead at {l['kmh']:.0f} km/h ({l['m'] / max(l['kmh'] / 3.6, 1):.0f} s), limit there {l.get('limit', 'unknown')}, here {l.get('limitHere', 'unknown')}: {l.get('event', 'near')}")
        elif e == "signal": out(f"{at} signal {'played' if l['plays'] else 'FAILED'} through {', '.join(l['out']) or 'nothing'}")
        elif e == "pause": out(f"{at} pause suggested after {l['drivenS'] / 60:.0f} min: {l['m'] / 1000:.1f} km ahead, detour {l['detourS']:.0f} s")
        elif e == "pauseTooFar": out(f"{at} rest area left out, detour {l['detourS']:.0f} s")
        elif e == "border": out(f"{at} border sign{' with county' if l['county'] else ''}" + (f" {l['to']}" if places else ""))
        elif e == "borderHidden": out(f"{at} border crossed while hidden" + (f" {l['to']}" if places else ""))
        elif e == "details": out(f"{at} trip details shown: moving {l['moving'] / 60:.0f} min, standing {l['standing'] / 60:.0f} min, {l.get('late', 0) / 60:+.0f} min against the forecast")
        elif e == "notified": out(f"{at} notification {l['key'].split('-')[0]}")
        elif e == "noticeGone": out(f"{at} notice {l['key'].split('-')[0]} gone {l['m']:.0f} m before it")
        elif e == "notice": out(f"{at} " + (f"notice {l['key'].split('-')[0]}: {l['m'] / 1000:.1f} km, {l['m'] / max(l['pace'], 1) / 60:.1f} min ahead{turn}" if "key" in l else "notice gone"))
        else: out(f"{at} {e}")

    temperatures = of(lines, "roadTemperature")
    if temperatures:
        stations = [t for i, t in enumerate(temperatures) if i == 0 or t["station"] != temperatures[i - 1]["station"]]
        out(f"Road temperature from {len(stations)} stations, typically {middle([t['m'] for t in temperatures]) / 1000:.0f} km away, at most {max(t['m'] for t in temperatures) / 1000:.0f} km")
        for t in stations: out(f"{clock(t['t'])} {t['station'] + ' ' if places else ''}{t.get('c', '?')}° from {t['m'] / 1000:.1f} km {t['side']}")

    out("\n-- Network")
    feeds = of(lines, "feed")
    for name in sorted({f["feed"] for f in feeds}):
        mine = [f for f in feeds if f["feed"] == name]; good = [f for f in mine if "error" not in f]
        out(f"{name}: {len(good)} of {len(mine)} fetched, {sum(f['kb'] for f in good) / 1024:.1f} MB unpacked, typical {middle([f['ms'] for f in good])} ms" + "".join(f"; {clock(f['t'])} {f['error']}" for f in mine if "error" in f))
    detours = of(lines, "detour")
    if detours: out(f"Detour questions to Mapbox: {len(detours)}, failed {sum(not d['ok'] for d in detours)}, typical {middle([d['ms'] for d in detours])} ms, slowest {max(d['ms'] for d in detours)} ms")


parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("files", nargs="*", type=Path)
parser.add_argument("--list", action="store_true")
parser.add_argument("--places", action="store_true", help="show the names of suggested places")
options = parser.parse_args()
if not options.files:
    fetch()
    trips = sorted(SAVED.rglob("trip-*.jsonl"))
    if not trips: sys.exit("No trips on the phone yet.")
    if options.list: print("\n".join(f"{t.relative_to(ROOT)}  {clock(read(t)[-1]['t']) if read(t) else 'empty'}" for t in trips))
    else: options.files = trips[-1:]
    reports = sorted(p.name for p in SAVED.rglob("*.json"))
    if reports: print(f"System reports: {', '.join(reports)}\n")
for file in options.files: summarise(file, options.places); print()
