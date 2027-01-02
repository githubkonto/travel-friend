Real answers from the open Valhalla server of FOSSGIS (valhalla1.openstreetmap.de), fetched 2027-01-01 and 2027-01-02 between public places.
Parts that `ValhallaRoute` does not read are taken away: banners, intersections and SSML, and in the first two the lines of the steps.

`ROUTE_ANSWERS=<folder> swift test --filter RouteFollower` also drives the routes in another folder, such as the one of `route-compare`.
`GPS_DRIFT=8` tries larger errors in the position than the usual 5 meters.

Map data © OpenStreetMap contributors, [ODbL](https://www.openstreetmap.org/copyright).
