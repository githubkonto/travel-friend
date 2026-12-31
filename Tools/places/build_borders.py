#!/usr/bin/env python3
"""Builds roadside.json from the same OpenStreetMap file as the places: the borders of municipalities and counties,
fast chargers, and where the ferries leave from.

Usage: ./build_borders.py   (needs osmium-tool and cache/sweden-latest.osm.pbf; see README.md)
"""
import json, math, re, subprocess, sys, tempfile, urllib.parse
from pathlib import Path

HERE = Path(__file__).resolve().parent
PBF = HERE / "cache" / "sweden-latest.osm.pbf"
OUTPUT = HERE.parent.parent / "App" / "Resources" / "roadside.json"
TOLERANCE = 12  # meters a border may move
FAST = 50  # kW
# Trafikverket's names of where its ferries leave from (FerryRoute, Harbor.Name), which come without positions.
HARBORS = """
    Adelsö; Ammer; Arnö; Aspö; Avan; Barum; Björkö; Blidö; Boheden; Bolmsö; Burö; Ekerö; Finnsbo; Fruvik; Fröjdendal; Furusund; Fyxnäs; Fårö; Fårösund;
    Gränna; Gräsö; Gunnesby; Hamburgsund; Hamburgö; Hampetorp; Hemsö; Holmön; Hyppeln; Håkansta; Högsäter; Hönö; Hörningsnäs; Isön; Ivö; Jaren;
    Karlskrona; Knippla; Kolhättan; Kornhall; Lilla Varholmen; Ljusterö; Lyr; Lyresten; Malmön; Malö; Munsö; Mörkö; Norderön; Norra Lagnö; Norra
    Sunderbyn; Norrfjärden; Norrkrog; Näsviken; Oknö; Rindö; Roparöbacken; Rörö; Sandudden; Skenäs; Skår; Slagsta; Stavre; Strinningen; Strömsund; Sund;
    Sunnaryd; Svanesund; Säter; Söderkrog; Tynningö; Vaxholm; Vinön; Visingsö; Värmdö; Västra Rödupp; Yxlan; Ängön; Öregrund; Östanå; Östra Rödupp
"""


def osmium(*arguments):
    subprocess.run(["osmium", *map(str, arguments), "--overwrite", "--no-progress"], check=True)


def text(value):
    """OPL writes special characters as %20%."""
    return re.sub(r"%([0-9a-fA-F]+)%", lambda m: chr(int(m.group(1), 16)), value)


def simplified(line):
    k_lat = 111195
    k_lon = k_lat * math.cos(math.radians(line[0][0]))
    keep, stack = {0, len(line) - 1}, [(0, len(line) - 1)]
    # A closed line has the same first and last point. The distance to that point then decides where it is split.
    while stack:
        first, last = stack.pop()
        (ay, ax), (by, bx) = line[first], line[last]
        dx, dy = (bx - ax) * k_lon, (by - ay) * k_lat
        squared, worst, index = dx * dx + dy * dy, 0, first
        for i in range(first + 1, last):
            x, y = (line[i][1] - ax) * k_lon, (line[i][0] - ay) * k_lat
            t = min(1, max(0, (x * dx + y * dy) / squared)) if squared else 0
            d = math.hypot(x - t * dx, y - t * dy)
            if d > worst:
                worst, index = d, i
        if worst > TOLERANCE:
            keep.add(index)
            stack += [(first, index), (index, last)]
    return [line[i] for i in sorted(keep)]


def packed(line):
    """Whole hundred-thousandths of a degree: the first point, then the steps from point to point."""
    out, last = [], (0, 0)
    for lat, lon in line:
        point = round(lat * 1e5), round(lon * 1e5)
        out += [point[0] - last[0], point[1] - last[1]]
        last = point
    return out


def borders(folder):
    osmium("tags-filter", PBF, "r/admin_level=4,7", "-o", folder / "admin.osm.pbf")
    osmium("cat", folder / "admin.osm.pbf", "-f", "opl", "-o", folder / "admin.opl")
    nodes, ways, found, counties = {}, {}, [], {}
    for row in open(folder / "admin.opl", encoding="utf-8"):
        fields = {f[0]: f[1:] for f in row.rstrip("\n").split(" ") if f}
        number = row.split(" ", 1)[0][1:]
        if row[0] == "n" and "x" in fields:
            nodes["n" + number] = float(fields["y"]), float(fields["x"])
        elif row[0] == "w":
            ways["w" + number] = [r.split("x")[0] for r in fields.get("N", "").split(",") if r]
        elif row[0] == "r":
            tags = dict(map(text, t.split("=", 1)) for t in fields.get("T", "").split(",") if "=" in t)
            code = tags.get("ref:scb") or tags.get("ref:SE:scb")
            if tags.get("boundary") != "administrative" or not code:
                continue
            if tags["admin_level"] == "4":
                counties[code.zfill(2)] = tags.get("name:sv") or tags["name"]
            elif tags["admin_level"] == "7":
                members = [m.split("@")[0] for m in fields["M"].split(",") if m[0] == "w" and m.split("@")[1] in ("outer", "inner", "")]
                found.append((code.zfill(4), tags.get("name:sv") or tags["name"], members))
    used = {}
    municipalities = []
    for code, name, members in sorted(found):
        missing = [m for m in members if m not in ways or not all(n in nodes for n in ways[m])]
        ends = [e for m in members if m in ways for e in (ways[m][0], ways[m][-1])]
        if missing or any(ends.count(e) % 2 for e in set(ends)):
            sys.exit(f"The border of {name} is not closed: {missing[:3]}")
        municipalities.append({"id": code, "name": name, "lines": [used.setdefault(m, len(used)) for m in members]})
    lines = [packed(simplified([nodes[n] for n in ways[m]])) for m in used]
    return counties, municipalities, lines


def power(tags):
    """The strongest plug in kW, when it is stated."""
    values = []
    for key, value in tags.items():
        if key.startswith("socket:") and key.endswith(":output") or key == "charging_station:output":
            for number, unit in re.findall(r"(\d+(?:[.,]\d+)?)\s*(kw|w)?", value.lower()):
                number = float(number.replace(",", "."))
                values.append(number / 1000 if unit == "w" or number > 1000 else number)
    return max((v for v in values if v <= 1000), default=None)


def chargers(folder):
    osmium("tags-filter", PBF, "nwr/amenity=charging_station", "-o", folder / "chargers.osm.pbf")
    osmium("export", folder / "chargers.osm.pbf", "-f", "geojsonseq", "-x", "print_record_separator=false", "-u", "type_id",
           "--geometry-types=point,polygon", "-o", folder / "chargers.geojsonseq")
    result = []
    for row in open(folder / "chargers.geojsonseq", encoding="utf-8"):
        feature = json.loads(row)
        t, points = feature["properties"], feature["geometry"]["coordinates"]
        kw = power(t)
        if (kw or 0) < FAST or t.get("access") in ("private", "no", "customers") or t.get("motorcar") == "no":
            continue
        while not isinstance(points[0], (int, float)):
            points = points[0]
        plugs = sum(int(t[k]) for k in ("socket:type2_combo", "socket:chademo", "socket:tesla_supercharger", "socket:tesla_supercharger_ccs") if t.get(k, "").isdigit())
        operator = t.get("operator") or t.get("brand") or t.get("network") or ""
        result.append({"id": feature["id"], "name": t.get("name") or operator, "operator": operator, "kw": round(kw), "plugs": plugs or None,
                       "lat": round(points[1], 5), "lon": round(points[0], 5)})
    return sorted((c for c in result if c["name"]), key=lambda c: c["id"])


def harbors(folder):
    """Every place with the name of a harbor that lies near the end of a car ferry."""
    osmium("tags-filter", PBF, "wr/route=ferry", "n/amenity=ferry_terminal", "nwr/place", "-o", folder / "ferries.osm.pbf")
    osmium("export", folder / "ferries.osm.pbf", "-f", "geojsonseq", "-x", "print_record_separator=false", "--geometry-types=point,linestring,polygon",
           "-o", folder / "ferries.geojsonseq")
    wanted = {" ".join(n.split()) for n in HARBORS.split(";")}
    ends, places = [], []
    for row in open(folder / "ferries.geojsonseq", encoding="utf-8"):
        feature = json.loads(row)
        t, points = feature["properties"], feature["geometry"]["coordinates"]
        if t.get("route") == "ferry" and feature["geometry"]["type"] == "LineString":
            if "yes" in (t.get("motor_vehicle"), t.get("motorcar"), t.get("vehicle")) or "rafikverket" in t.get("operator", ""):
                ends += [points[0], points[-1]]
        elif t.get("name") in wanted and feature["geometry"]["type"] != "LineString":
            while not isinstance(points[0], (int, float)):  # an island, by the middle of its outline
                points = points[0] if not isinstance(points[0][0], (int, float)) else [(min(c) + max(c)) / 2 for c in zip(*points)]
            places.append((t["name"], points, "place" in t))
    meters = lambda a, b: math.hypot((a[1] - b[1]) * 111195, (a[0] - b[0]) * 111195 * math.cos(math.radians(a[1])))
    result = {}
    for name, point, _ in sorted(places, key=lambda p: p[2]):  # landing places first
        if min(meters(point, e) for e in ends) < 6000 and not any(meters(point, o) < 3000 for o in result.get(name, [])):
            result.setdefault(name, []).append(point)
    print("Harbors without a position:", ", ".join(sorted(wanted - set(result))) or "none")
    return [{"name": n, "lat": round(p[1], 5), "lon": round(p[0], 5)} for n in sorted(result) for p in result[n]]


def main():
    if not PBF.exists():
        sys.exit(f"Missing {PBF}. See README.md")
    with tempfile.TemporaryDirectory() as folder:
        folder = Path(folder)
        counties, municipalities, lines = borders(folder)
        stations = chargers(folder)
        landings = harbors(folder)
    if len(counties) != 21 or len(municipalities) != 290:
        sys.exit(f"Expected 21 counties and 290 municipalities, found {len(counties)} and {len(municipalities)}")
    OUTPUT.write_text(json.dumps({"counties": counties, "municipalities": municipalities, "lines": lines, "chargers": stations, "harbors": landings},
                                 ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"{len(lines)} lines with {sum(map(len, lines)) // 2} points, {len(stations)} fast chargers, {len(landings)} harbors, {OUTPUT.stat().st_size / 1e6:.2f} MB")


if __name__ == "__main__":
    main()
