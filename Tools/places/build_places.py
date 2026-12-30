#!/usr/bin/env python3
"""Builds places.sqlite, the database of Swedish places that ships with the app.

Usage: ./build_places.py [--quick]   (needs osmium-tool; see README.md)
  --quick  use only texts and picture credits that are already cached

Wikimedia allows 10 requests a minute from anonymous clients and 200 from clients that give contact
details. Set PLACES_CONTACT to an email or URL to use the higher limit.

Online lookups are cached in cache/api, so a second run is fast. Delete cache/ for fresh data.
Sources: OpenStreetMap (ODbL), Wikidata (CC0), Swedish Wikipedia (CC BY-SA), Wikimedia Commons (per image).
"""
import collections, concurrent.futures, gzip, hashlib, html, json, math, os, re, sqlite3, ssl, subprocess, sys, threading, time
import urllib.error, urllib.parse, urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
CACHE = HERE / "cache"
API_CACHE = CACHE / "api"
PBF = CACHE / "sweden-latest.osm.pbf"
CANDIDATES = CACHE / "candidates.osm.pbf"
GEOJSON = CACHE / "candidates.geojsonseq"
OUTPUT = HERE.parent.parent / "App" / "Resources" / "places.sqlite"
PBF_URL = "https://download.geofabrik.de/europe/sweden-latest.osm.pbf"
PAGE_DUMP = CACHE / "svwiki-page.sql.gz"
# Official mirror at Umeå University; dumps.wikimedia.org has the same files but can be very slow.
PAGE_DUMP_URL = "https://mirror.accum.se/mirror/wikimedia.org/dumps/svwiki/20261201/svwiki-20261201-page.sql.gz"
CONTACT = os.environ.get("PLACES_CONTACT", "").strip()
USER_AGENT = f"places-build-script/1.0 ({CONTACT})" if CONTACT else "places-build-script/1.0"
WIKIMEDIA_PER_MINUTE = 150 if CONTACT else 9
QUICK = "--quick" in sys.argv

TAG_FILTERS = """
nwr/tourism=attraction,museum,viewpoint,zoo,theme_park,gallery,aquarium nwr/historic nwr/heritage
nwr/man_made=lighthouse,windmill,watermill nwr/waterway=waterfall nwr/natural=cave_entrance,beach,arch
nwr/leisure=nature_reserve,water_park,playground,bathing_place,adventure_park,swimming_area,miniature_golf
wr/boundary=national_park nwr/amenity=cafe,restaurant,ice_cream,fast_food,place_of_worship nwr/shop=farm
""".split()

# tag -> (category, kind, base score). The first match wins, so the most specific come first.
KINDS = [
    ("boundary=national_park", "nature", "national_park", .62),
    ("tourism=zoo", "family", "zoo", .50), ("tourism=theme_park", "family", "theme_park", .50),
    ("tourism=aquarium", "family", "aquarium", .50), ("leisure=water_park", "family", "water_park", .35),
    ("leisure=adventure_park", "family", "adventure_park", .42),
    ("historic=castle", "culture", "castle", .45), ("historic=fort", "culture", "fort", .38),
    ("historic=ruins", "culture", "ruins", .36), ("historic=rune_stone", "culture", "rune_stone", .32),
    ("historic=manor", "culture", "manor", .30), ("historic=shieling", "culture", "shieling", .35),
    ("tourism=museum", "culture", "museum", .42), ("tourism=gallery", "culture", "gallery", .28),
    ("man_made=lighthouse", "culture", "lighthouse", .32), ("man_made=windmill", "culture", "mill", .28),
    ("man_made=watermill", "culture", "mill", .32), ("historic=mine", "culture", "mine", .26),
    ("historic=ship", "culture", "ship", .32), ("historic=industrial", "culture", "industrial", .30),
    ("waterway=waterfall", "nature", "waterfall", .42), ("natural=cave_entrance", "nature", "cave", .36),
    ("natural=arch", "nature", "rock_formation", .36), ("tourism=viewpoint", "nature", "viewpoint", .42),
    ("amenity=place_of_worship", "culture", "church", .20), ("historic=church", "culture", "church", .24),
    ("shop=farm", "food", "farm_shop", .30), ("amenity=cafe", "food", "cafe", .25),
    ("amenity=ice_cream", "food", "ice_cream", .15), ("amenity=restaurant", "food", "restaurant", .20),
    ("amenity=fast_food", "food", "fast_food", .17),
    ("leisure=nature_reserve", "nature", "nature_reserve", .24),
    ("natural=beach", "nature", "beach", .30), ("leisure=bathing_place", "nature", "beach", .30),
    ("leisure=swimming_area", "nature", "beach", .28),
    ("tourism=attraction", "culture", "attraction", .40),
    ("historic=archaeological_site", "culture", "archaeological_site", .24),
    ("historic=monument", "culture", "monument", .22), ("historic=city_gate", "culture", "monument", .28),
    ("historic=building", "culture", "historic_building", .22), ("historic=yes", "culture", "historic_building", .18),
    ("historic=farm", "culture", "historic_building", .26), ("historic=memorial", "culture", "monument", .12),
    ("leisure=miniature_golf", "family", "miniature_golf", .28), ("leisure=playground", "family", "playground", .22),
]
FAST_FOOD = re.compile(r"pizz|kebab|sushi|burger|hamburg|thai|kina|wok|grill|falafel|asian|indisk|sportbar|pub\b|lunch", re.I)
# Chains that are easy to stop at on a car trip, so they are always along.
ROADSIDE = re.compile(r"burger|hamburg|mcdonald|^max\b|sibylla|frasses|biltema|ikea|rasta\b|dinners", re.I)
CHARMING = re.compile(r"gård|konditori|värdshus|gästgiv|herrgård|sommarcaf|våffel|kaffestug|trädgård|slott|kvarn|rosteri|bageri|hembygd|café i |skärgård|rökeri|mejeri|handelsträdg", re.I)
GENERIC = re.compile(r"^(lekplats(en)?|badplats(en)?|utsikt(splats|spunkt)?(en)?|café(et)?|cafe|restaurang(en)?|kiosk(en)?|ruin|minigolf|bad(et)?|strand(en)?|kyrka(n)?|kapell(et)?|museum|museet)$", re.I)
# "Hamngatan 35" says nothing about a sight. Cafés and restaurants are often named like that on purpose.
ADDRESS = re.compile(r"^[^\d,]*(gata|gatan|gränd|gränden|väg|vägen|allé|allén|stig|stigen|torg|torget|plan|esplanaden|backen|brinken|kajen)"
                     r" \d+\s?[a-z]?([-–]\d+\s?[a-z]?)?$", re.I)
# Shops for restaurants and stores, not for visitors.
WHOLESALE = re.compile(r"grossist|partihandel|engros", re.I)
# Wrong in OpenStreetMap, found while driving. n4486252411: Lindgrens Frukt & Grönt, a wholesaler marked as a farm shop.
EXCLUDED = {"n4486252411"}
CLOSES = {"museum", "zoo", "theme_park", "aquarium", "water_park", "gallery"}


def log(*parts):
    print(f"[{time.strftime('%H:%M:%S')}]", *parts, flush=True)


# --- OpenStreetMap ---------------------------------------------------------------------------

def extract():
    if not PBF.exists():
        sys.exit(f"Missing {PBF}\nDownload it: curl -L -o {PBF} {PBF_URL}")
    used = CACHE / "filters.txt"
    changed = not used.exists() or used.read_text() != "\n".join(TAG_FILTERS)
    if changed or not GEOJSON.exists() or GEOJSON.stat().st_mtime < PBF.stat().st_mtime:
        log("Filtering OpenStreetMap")
        subprocess.run(["osmium", "tags-filter", PBF, *TAG_FILTERS, "-o", CANDIDATES, "--overwrite", "--no-progress"], check=True)
        subprocess.run(["osmium", "export", CANDIDATES, "-f", "geojsonseq", "-x", "print_record_separator=false", "-u", "type_id",
                        "--geometry-types=point,linestring,polygon", "-o", GEOJSON, "--overwrite", "--no-progress"], check=True)
        used.write_text("\n".join(TAG_FILTERS))


def center(geometry):
    lats, lons = [], []

    def walk(c):
        if isinstance(c[0], (int, float)):
            lons.append(c[0]); lats.append(c[1])
        else:
            for x in c:
                walk(x)
    walk(geometry["coordinates"])
    return (min(lats) + max(lats)) / 2, (min(lons) + max(lons)) / 2


def osm_id(raw):
    """osmium area ids: even = way * 2, odd = relation * 2 + 1. Returns (reference, stable integer)."""
    kind, number = raw[0], int(raw[1:])
    if kind == "a":
        kind, number = ("r", number // 2) if number % 2 else ("w", number // 2)
    return f"{kind}{number}", number * 4 + "nwr".index(kind)


def classify(t):
    for tag, category, kind, base in KINDS:
        key, value = tag.split("=")
        if t.get(key) == value:
            return category, kind, base
    if "heritage" in t and "wikidata" in t:
        return "culture", "historic_building", .22
    return None


def read_candidates():
    names, rows = collections.Counter(), []
    with open(GEOJSON) as f:
        for line in f:
            feature = json.loads(line)
            t = feature["properties"]
            name = (t.get("name:sv") or t.get("name") or "").strip()
            found = classify(t)
            if not found or not name or GENERIC.match(name) or t.get("access") in ("private", "no"):
                continue
            if any(k.startswith(("disused", "abandoned", "demolished", "razed")) for k in t):
                continue
            category, kind, base = found
            if kind == "attraction" and "attraction" in t:  # rides and animal enclosures
                continue
            if kind == "church" and "wikidata" not in t:
                continue
            if category != "food" and "wikidata" not in t and ADDRESS.match(name):
                continue
            if osm_id(feature["id"])[0] in EXCLUDED or WHOLESALE.search(name) or t.get("shop") == "wholesale" or "wholesale" in t:
                continue
            if category == "food":
                names[name.lower()] += 1
            if category == "culture" and t.get("leisure") == "nature_reserve" and kind not in ("castle", "ruins", "museum"):
                category, kind, base = "nature", "nature_reserve", max(base, .28)
            ref, number = osm_id(feature["id"])
            lat, lon = center(feature["geometry"])
            rows.append(dict(id=number, ref=ref, name=name, category=category, kind=kind, base=base, lat=lat, lon=lon, tags=t))
    for r in rows:
        if r["category"] == "food":
            words = r["name"] + " " + r["tags"].get("cuisine", "")
            r["chain"] = any(k.startswith("brand") for k in r["tags"]) or names[r["name"].lower()] >= 4
            if r["kind"] == "fast_food" and "caf" in r["name"].lower():
                r["kind"] = "cafe"
            # Only shown when the user asks for fast food.
            r["fast"] = (r["tags"].get("amenity") == "fast_food" or bool(FAST_FOOD.search(words))) and not (r["chain"] and bool(ROADSIDE.search(words)))
    parks = [r for r in rows if r["kind"] in ("zoo", "theme_park")]
    return [r for r in rows if not (r["kind"] == "attraction" and "wikidata" not in r["tags"]
                                    and any(meters(r, p) < 600 for p in parks))]


def meters(a, b):
    k = 111195
    return math.hypot((a["lat"] - b["lat"]) * k, (a["lon"] - b["lon"]) * k * math.cos(math.radians(a["lat"])))


# --- Online lookups --------------------------------------------------------------------------

# python.org builds of Python come without root certificates, so use the ones in macOS.
SYSTEM_CERTIFICATES = Path("/etc/ssl/cert.pem")
TLS = ssl.create_default_context(cafile=SYSTEM_CERTIFICATES if SYSTEM_CERTIFICATES.exists() else None)


class Pace:
    """Spreads requests evenly to stay below a limit per minute."""
    def __init__(self, per_minute):
        self.gap, self.next, self.lock = 60 / per_minute, 0.0, threading.Lock()

    def wait(self):
        with self.lock:
            start = max(time.monotonic(), self.next)
            self.next = start + self.gap
        time.sleep(max(0, start - time.monotonic()))


WIKIMEDIA_PACE = Pace(WIKIMEDIA_PER_MINUTE)


def fetch(url, params, pace=None):
    body = urllib.parse.urlencode(params).encode()
    path = API_CACHE / (hashlib.sha256(url.encode() + body).hexdigest()[:32] + ".json")
    if not pace and path.exists():
        return json.loads(path.read_text())
    for attempt in range(6):
        if pace:
            pace.wait()
        try:
            request = urllib.request.Request(url, body, {"User-Agent": USER_AGENT, "Accept": "application/json"})
            with urllib.request.urlopen(request, timeout=65, context=TLS) as response:
                data = json.load(response)
            if "error" in data:
                raise RuntimeError(data["error"])
            if not pace:
                path.write_text(json.dumps(data))
            return data
        except (urllib.error.URLError, TimeoutError, ConnectionError, json.JSONDecodeError, RuntimeError) as error:
            if isinstance(getattr(error, "reason", None), ssl.SSLCertVerificationError):
                raise
            wait = 2 ** attempt
            if isinstance(error, urllib.error.HTTPError):
                if error.code not in (429, 500, 502, 503, 504):
                    raise
                retry = error.headers.get("Retry-After", "")
                wait = max(wait, int(retry)) if retry.isdigit() else wait
            last = error
            time.sleep(min(wait, 60))
    raise RuntimeError(f"Gave up on {url}: {last}")


def batched(label, items, size, work, threads):
    items = list(items)
    batches = [items[i:i + size] for i in range(0, len(items), size)]
    log(f"{label}: {len(items)} in {len(batches)} requests")
    result = {}
    with concurrent.futures.ThreadPoolExecutor(threads) as pool:
        for part in pool.map(work, batches):
            result.update(part)
    return result


def remembered(name, items, size, work):
    """Like `batched`, but keeps each answer in cache/<name>.jsonl, so new scores never cause new lookups."""
    path = CACHE / f"{name}.jsonl"
    known = dict(json.loads(line) for line in path.open()) if path.exists() else {}
    missing = [] if QUICK else [i for i in items if i not in known]
    log(f"{name}: {len(items)} wanted, {len(missing)} to fetch, about {len(missing) / size / WIKIMEDIA_PER_MINUTE:.0f} min")
    with path.open("a") as f:
        for start in range(0, len(missing), size):
            batch = missing[start:start + size]
            answers = work(batch)
            for item in batch:
                known[item] = answers.get(item)
                f.write(json.dumps([item, known[item]], ensure_ascii=False) + "\n")
            f.flush()
    return {k: v for k, v in known.items() if v}


def wikidata(ids):
    query = f"""SELECT ?i ?links ?img ?title ?end ?text WHERE {{ VALUES ?i {{ {' '.join('wd:' + i for i in ids)} }}
      ?i wikibase:sitelinks ?links. OPTIONAL {{ ?i wdt:P18 ?img }} OPTIONAL {{ ?i wdt:P576|wdt:P3999 ?end }}
      OPTIONAL {{ ?a schema:about ?i; schema:isPartOf <https://sv.wikipedia.org/>; schema:name ?title }}
      OPTIONAL {{ ?i schema:description ?text FILTER(LANG(?text) = "sv") }} }}"""
    out = {}
    for b in fetch("https://query.wikidata.org/sparql", {"query": query, "format": "json"})["results"]["bindings"]:
        entry = out.setdefault(b["i"]["value"].rsplit("/", 1)[1], {})
        entry["links"] = int(b["links"]["value"])
        if "img" in b and "image" not in entry:
            entry["image"] = urllib.parse.unquote(b["img"]["value"].rsplit("/", 1)[1]).replace("_", " ")
        if "title" in b:
            entry["title"] = b["title"]["value"]
        if "text" in b:
            entry["text"] = b["text"]["value"]
        entry["ended"] = entry.get("ended", False) or "end" in b
    return out


def mediawiki(host, titles, params, read):
    """Runs a query to the end, following continuation and mapping redirects back to the asked title."""
    base = {"action": "query", "format": "json", "formatversion": "2", "redirects": "1", "titles": "|".join(titles), **params}
    out, more = {}, {}
    while True:
        data = fetch(f"https://{host}/w/api.php", {**base, **more}, WIKIMEDIA_PACE)
        back = collections.defaultdict(list)
        for title in titles:
            back[title].append(title)
        for key in ("normalized", "redirects"):
            for r in data["query"].get(key, []):
                back[r["to"]] += back.get(r["from"], [])
        for page in data["query"].get("pages", []):
            value = read(page)
            if value is not None:
                for title in back.get(page["title"], [page["title"]]):
                    out[title] = value
        more = data.get("continue")
        if not more:
            return out


def article_lengths(titles):
    """Reads lengths from Wikipedia's bulk file instead of asking about 10 000 articles online."""
    if not PAGE_DUMP.exists():
        sys.exit(f"Missing {PAGE_DUMP}\nDownload it: curl -L -o {PAGE_DUMP} {PAGE_DUMP_URL}")
    log("Reading article lengths")
    row = re.compile(rb"\(\d+,0,'((?:[^'\\]|\\.)*)',\d,\d,[\d.e-]+,'\d+',(?:'\d*'|NULL),\d+,(\d+),")
    wanted = {t.replace(" ", "_").encode(): t for t in titles}
    found = {}
    with gzip.open(PAGE_DUMP) as f:
        for line in f:
            for title, length in row.findall(line):
                if b"\\" in title:
                    title = re.sub(rb"\\(.)", rb"\1", title)
                if title in wanted:
                    found[wanted[title]] = int(length)
    return found


def summaries(titles):
    def read(page):
        text = re.sub(r"\s+", " ", re.sub(r"\s*\([^()]*\)", "", page.get("extract") or "")).strip()
        if len(text) < 30:
            return None
        if len(text) > 300:
            cut = text[:300].rfind(". ")
            text = text[:cut + 1] if cut > 80 else text[:297].rsplit(" ", 1)[0] + "…"
        return text
    return mediawiki("sv.wikipedia.org", titles, {"prop": "extracts", "exintro": "1", "explaintext": "1",
                                                  "exsentences": "2", "exlimit": "20"}, read)


def image_credits(files):
    def read(page):
        meta = (page.get("imageinfo") or [{}])[0].get("extmetadata")
        if not meta:
            return None
        plain = lambda s: re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", s))).strip()
        raw = meta.get("Artist", {}).get("value", "")
        artist = plain(raw)
        if len(artist) > 60:  # long templates: use the first linked user instead
            link = re.search(r'title="(?:User|Användare):([^"/]+)', raw)
            artist = html.unescape(link.group(1)) if link else artist[:57] + "…"
        return artist or "Okänd", plain(meta.get("LicenseShortName", {}).get("value", "")) or "Se Wikimedia Commons"
    found = mediawiki("commons.wikimedia.org", ["File:" + f for f in files],
                      {"prop": "imageinfo", "iiprop": "extmetadata", "iiextmetadatafilter": "Artist|LicenseShortName"}, read)
    return {k.removeprefix("File:"): v for k, v in found.items()}


# --- Scoring ---------------------------------------------------------------------------------

def log_scale(value, low, high):
    """0 at `low` or less, 1 at `high` or more."""
    return min(1, max(0, math.log(max(value, 1) / low) / math.log(high / low)))


def score(r):
    """For food this is only what is always true. The app adds more for being open and close to the road."""
    t = r["tags"]
    # How much has been written about the place, and in how many languages. Bot-written stubs give about 0.
    notability = .5 * log_scale(r.get("length", 0), 3_000, 50_000) + .5 * log_scale(r.get("links", 0), 2, 30)
    s = r["base"] + .45 * notability
    s += .05 * bool(r.get("image")) + .03 * bool(r.get("summary"))
    s += .04 * ("heritage" in t)
    if r["category"] == "food":
        s += .08 * bool(website(t)) + .05 * (t.get("outdoor_seating", "no") != "no")
        s += .15 * bool(CHARMING.search(r["name"])) + .08 * bool("tourism" in t or "historic" in t)
        s -= .08 * r["chain"]  # where there is a choice, the local place goes first
    else:
        s += .03 * bool(website(t)) + .03 * bool(t.get("tourism") in ("attraction", "museum") and r["kind"] not in ("attraction", "museum"))
    return round(min(.99, s), 3)


def is_kept(r):
    if r["category"] != "food":
        return r["score"] >= .30
    # Leaves out food places that can hardly reach the limit of the app, .40: open adds .25 and close to the road .12.
    return r["score"] + .12 + .25 * ("opening_hours" in r["tags"]) >= .35


def website(t):
    url = t.get("website") or t.get("contact:website") or t.get("url")
    return url if url and url.startswith("http") else None


def deduplicate(rows):
    rows.sort(key=lambda r: (-r["score"], r["id"]))
    seen, by_name, kept = set(), collections.defaultdict(list), []
    for r in rows:
        q = r["tags"].get("wikidata")
        near = 5000 if r["kind"] in ("nature_reserve", "national_park") else 700
        if (q and q in seen) or any(meters(r, o) < near for o in by_name[r["name"].lower()]):
            continue
        if q:
            seen.add(q)
        by_name[r["name"].lower()].append(r)
        kept.append(r)
    return kept


def write(rows):
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    temporary = OUTPUT.with_suffix(".tmp")
    temporary.unlink(missing_ok=True)
    db = sqlite3.connect(temporary)
    db.executescript("""
        CREATE TABLE places(id INTEGER PRIMARY KEY, name TEXT NOT NULL, category TEXT NOT NULL, kind TEXT NOT NULL,
          lat REAL NOT NULL, lon REAL NOT NULL, score REAL NOT NULL, summary TEXT, image_file TEXT, image_author TEXT,
          image_license TEXT, wiki_title TEXT, website TEXT, opening_hours TEXT, osm_ref TEXT, wikidata TEXT, fast_food INTEGER NOT NULL);
        CREATE VIRTUAL TABLE places_rtree USING rtree(id, min_lat, max_lat, min_lon, max_lon);
        CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT);""")
    for r in sorted(rows, key=lambda r: r["id"]):
        t = r["tags"]
        author, license = r.get("credit", (None, None))
        db.execute("INSERT INTO places VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", (
            r["id"], r["name"], r["category"], r["kind"], round(r["lat"], 6), round(r["lon"], 6), r["score"], r.get("summary"),
            r.get("image"), author, license, r.get("title"), website(t), t.get("opening_hours"), r["ref"], t.get("wikidata"), int(r.get("fast", False))))
        db.execute("INSERT INTO places_rtree VALUES(?,?,?,?,?)", (r["id"], r["lat"], r["lat"], r["lon"], r["lon"]))
    db.execute("INSERT INTO meta VALUES('osm_date', ?)", (time.strftime("%Y-%m-%d", time.gmtime(PBF.stat().st_mtime)),))
    db.commit()
    db.execute("VACUUM")
    db.close()
    temporary.replace(OUTPUT)


def capitalized(text):
    return text[0].upper() + text[1:] if text else None


def main():
    API_CACHE.mkdir(parents=True, exist_ok=True)
    extract()
    rows = read_candidates()
    log(f"{len(rows)} named candidates")

    # Chains and fast food are not looked up: nothing is written about the single restaurant.
    valid = sorted({r["tags"]["wikidata"] for r in rows if not r.get("chain") and not r.get("fast") and re.fullmatch(r"Q\d+", r["tags"].get("wikidata", ""))})
    facts = batched("Wikidata", valid, 300, wikidata, 4)
    for r in rows:
        f = facts.get(r["tags"].get("wikidata"), {})
        r["title"], r["image"], r["ended"] = f.get("title"), f.get("image"), f.get("ended", False)
        r["links"], r["text"] = f.get("links", 0), f.get("text")
        commons = r["tags"].get("wikimedia_commons", "")
        if not r["image"] and commons.startswith("File:"):
            r["image"] = commons[5:].replace("_", " ")
        if r["image"] and not r["image"].lower().endswith((".jpg", ".jpeg", ".png")):
            r["image"] = None
        if r["kind"] == "theme_park" and "museum" in (r["text"] or "").lower():  # Skansen and similar
            r["category"], r["kind"] = "culture", "museum"
    rows = [r for r in rows if not (r["ended"] and r["kind"] in CLOSES)]

    lengths = article_lengths({r["title"] for r in rows if r["title"]})
    log(f"{len(lengths)} lengths")
    for r in rows:
        r["length"] = lengths.get(r["title"], 0)
        r["score"] = score(r)
    rows = [r for r in deduplicate(rows) if is_kept(r)]
    log(f"{len(rows)} places kept")

    # Best places first, so an interrupted run still leaves the most useful answers in the cache.
    best = lambda key, lowest: list(dict.fromkeys(r[key] for r in rows if r[key] and r["score"] >= lowest))
    credits = remembered("credits", best("image", 0), 50, image_credits)
    # Without a creator's name, only pictures that are free of conditions can be used.
    nameless = re.compile(r"own work|eget arbete|self|okänd|unknown( author)?", re.I)
    credits = {f: (("Okänd", license) if nameless.fullmatch(author) else (author, license)) for f, (author, license) in credits.items()
               if not nameless.fullmatch(author) or re.search(r"public domain|cc0|^pd", license, re.I)}
    texts = remembered("texts", best("title", .45), 20, summaries)
    for r in rows:
        r["summary"] = texts.get(r["title"]) or capitalized(r["text"])
        r["credit"] = credits.get(r["image"], (None, None))
        if not r["credit"][0]:  # never show a picture we cannot credit
            r["image"] = None
    write(rows)
    log(f"Wrote {OUTPUT} ({OUTPUT.stat().st_size / 1e6:.1f} MB)")
    for (category, kind), n in collections.Counter((r["category"], r["kind"]) for r in rows).most_common():
        print(f"  {category:8} {kind:20} {n}")


if __name__ == "__main__":
    main()
