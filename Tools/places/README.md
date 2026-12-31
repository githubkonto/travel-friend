# Place database

`build_places.py` creates `App/Resources/places.sqlite`.

```
mkdir -p cache
curl -L -o cache/sweden-latest.osm.pbf https://download.geofabrik.de/europe/sweden-latest.osm.pbf   # 1.1 GB
curl -L -o cache/svwiki-page.sql.gz https://mirror.accum.se/mirror/wikimedia.org/dumps/svwiki/20261201/svwiki-20261201-page.sql.gz   # 0.2 GB
./build_places.py          # --quick uses only answers that are already cached
```

It picks candidates from OpenStreetMap, looks them up in Wikidata, Swedish Wikipedia and Wikimedia Commons, and scores them.
The score reflects type, length and number of language versions of the Wikipedia article, pictures, heritage status and data completeness. It is not a visitor rating.

- Food places are scored apart from sights: type, website, a name that promises something, and a little less for chains.
  The app adds to that when the place is open on arrival and close to the road. `fast_food` marks pizzerias, grills, sushi and
  the like, which are only shown when the user has chosen it. Hamburger chains, IKEA, Biltema and roadside chains are not marked.
- Change types and base scores in `KINDS`, and the weights in `score()`.
- Online answers are cached in `cache/`: Wikidata in `api/`, Wikipedia texts in `texts.jsonl`, picture credits in `credits.jsonl`.
  Delete them for fresh facts.
- Wikimedia allows 10 requests a minute from anonymous clients, so the first full build is slow. Set `PLACES_CONTACT`
  to an email or URL to be allowed 200 a minute. The address is sent to Wikimedia with every request.
- Pictures without a known creator are left out.

`build_borders.py` creates `App/Resources/roadside.json` from the same OpenStreetMap file, without any online questions: the borders of
municipalities and counties, chargers of at least 50 kW, and the harbors of Trafikverket's ferries. It lists harbors it could not place;
for those, the app shows departures in both directions.
