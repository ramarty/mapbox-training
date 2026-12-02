<!-- Generated from mapbox_tutorial_python.src.md by _build/execute_md.py. Edit the .src.md file. -->

# Analyzing Mobility with Mapbox Data (Python)

This tutorial shows how to collect and analyze two types of mobility data from Mapbox, using **Nairobi, Kenya** as an example:

1. **Origin–destination (O-D) travel times** from the [Directions API](https://docs.mapbox.com/api/navigation/directions/): travel time, distance and route between two points, under live traffic or at a future departure time (typical traffic).
2. **Traffic levels** from the [Mapbox Traffic v1 tileset](https://docs.mapbox.com/data/tilesets/reference/mapbox-traffic-v1/): live congestion (`low`, `moderate`, `heavy`, `severe`) for road segments across an entire area.

An [R version](../R/mapbox_tutorial_r.md) of this tutorial does the same steps.

**Contents**

1. [About Mapbox](#1-about-mapbox)
2. [Setup: token and packages](#2-setup-token-and-packages)
3. [Origin–destination travel times](#3-origindestination-travel-times)
4. [Traffic levels](#4-traffic-levels)
5. [Combining O-D and traffic levels](#5-combining-o-d-and-traffic-levels)
6. [Exercise: your city](#6-exercise-your-city)

---

## 1. About Mapbox

[Mapbox](https://www.mapbox.com/) is a mapping and location platform (an alternative to Google Maps). Its traffic information comes from anonymized GPS data from apps and vehicles that use Mapbox. Two of its APIs are useful for measuring mobility:

| | Directions API (O-D) | Traffic tileset (traffic levels) |
|---|---|---|
| What you get | Travel time (seconds), distance (meters), route geometry | Congestion level for each road segment |
| Traffic conditions | Live, or typical for a future departure time (`depart_at`) | Live only (updated about every 8 minutes) |
| Coverage | Only the routes you query | Every road with traffic data in the area |
| Free tier (per month) | 100,000 requests | 200,000 tile requests (Vector Tiles API) |
| Cost beyond free tier | $2.00 per 1,000 requests | $0.25 per 1,000 tiles |

Pricing: [mapbox.com/pricing](https://www.mapbox.com/pricing) (December 2026). Neither API provides **historical** data: to build a time series, query at regular intervals going forward (e.g., every 30 minutes on a server).

## 2. Setup: token and packages

### Get a token

1. Create a free account at [account.mapbox.com](https://account.mapbox.com/auth/signup/) (a payment method is needed to activate the account; you are only charged above the free tier).
2. Go to [account.mapbox.com/access-tokens](https://account.mapbox.com/access-tokens/).
3. Copy the **Default public token** (starts with `pk.`).

### Try it in your browser first

Every request is just a URL. Paste this into a browser (replacing `YOUR_TOKEN`) to see the raw JSON response for a trip from Jomo Kenyatta International Airport (JKIA) to the Nairobi CBD:

```
https://api.mapbox.com/directions/v5/mapbox/driving-traffic/36.9278,-1.3192;36.8233,-1.2884?access_token=YOUR_TOKEN
```

Note that coordinates are given as **longitude,latitude**, and origin and destination are separated by `;`.

### Install and load packages

There is no actively maintained Python package for these Mapbox APIs, so we call them directly with `requests`. For traffic tiles, `mercantile` finds the tiles covering an area and `mapbox-vector-tile` decodes them.

```bash
pip install requests pandas geopandas shapely matplotlib mercantile mapbox-vector-tile
```

```python
import os
import datetime as dt
import tempfile

import requests
import pandas as pd
import geopandas as gpd
import matplotlib.pyplot as plt
import numpy as np
import mercantile
import mapbox_vector_tile
import shapely
from shapely.geometry import shape, Point, LineString
from matplotlib.lines import Line2D

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 20)
pd.set_option("display.precision", 3)
```

### Store the token

The safest option is to store the token as an environment variable called `MAPBOX_TOKEN`, so it never appears in your code (e.g., add `export MAPBOX_TOKEN=pk.your_token_here` to `~/.zshrc` or `~/.bash_profile` on Mac/Linux, or use `setx MAPBOX_TOKEN pk.your_token_here` on Windows, then restart your terminal/IDE).

```python
MAPBOX_TOKEN = os.environ.get("MAPBOX_TOKEN")

# Alternatively, paste the token directly (but don't share or commit it!):
# MAPBOX_TOKEN = "pk.YOUR_TOKEN_HERE"
```

## 3. Origin–destination travel times

### Define locations

```python
# Coordinates: (longitude, latitude)
jkia      = (36.9278, -1.3192)  # Jomo Kenyatta International Airport (JKIA)
westlands = (36.8025, -1.2615)  # Westlands
cbd       = (36.8233, -1.2884)  # Nairobi CBD (Kenyatta International Convention Centre)
```

### A function to query the Directions API

The function builds the URL, sends the request, and returns the first (recommended) route. Key parameters:

- `profile`: `driving-traffic` (uses traffic), `driving` (no live traffic), `walking`, or `cycling`.
- `depart_at`: departure time in local time at the origin, formatted `YYYY-MM-DDThh:mm`. Leave as `None` for **live** traffic. Must be now or in the future.
- `overview`: `"false"` returns no route geometry; `"full"` returns the full route line.
- Other API parameters can be added as keyword arguments (e.g., `exclude="toll"`).

```python
def get_route(origin, destination, profile="driving-traffic",
              depart_at=None, overview="false", **other_params):
    coords = f"{origin[0]},{origin[1]};{destination[0]},{destination[1]}"
    url = f"https://api.mapbox.com/directions/v5/mapbox/{profile}/{coords}"

    params = {"access_token": MAPBOX_TOKEN, "overview": overview,
              "geometries": "geojson"}
    if depart_at is not None:
        params["depart_at"] = depart_at
    params.update(other_params)  # other parameters, e.g. exclude="toll"

    resp = requests.get(url, params=params, timeout=30)
    if resp.status_code != 200:
        raise RuntimeError(f"Mapbox error {resp.status_code}: {resp.json().get('message')}")
    return resp.json()["routes"][0]
```

A second function turns a route into a one-row table and **computes speed from duration and distance**:

```python
def summarise_route(route):
    typical = route.get("duration_typical", float("nan"))
    return pd.DataFrame([{
        "distance_km":          route["distance"] / 1000,
        "duration_min":         route["duration"] / 60,
        "duration_typical_min": typical / 60,
        "speed_kmh":            (route["distance"] / 1000) / (route["duration"] / 3600),
        "speed_typical_kmh":    (route["distance"] / 1000) / (typical / 3600),
        "delay_ratio":          route["duration"] / typical,  # > 1: slower than typical
    }])
```

### O-D pair 1: JKIA → CBD (live traffic)

```python
route_1 = get_route(jkia, cbd)
od_1 = summarise_route(route_1)
print(od_1)
```

```
#>    distance_km  duration_min  duration_typical_min  speed_kmh  speed_typical_kmh  delay_ratio
#> 0       16.872         29.92                32.828     33.835             30.837        0.911
```

`duration` reflects current (live) traffic, while `duration_typical` is the travel time under typical conditions for this time of day and day of week.

### O-D pair 2: Westlands → CBD (live traffic)

```python
route_2 = get_route(westlands, cbd)
od_2 = summarise_route(route_2)
print(od_2)
```

```
#>    distance_km  duration_min  duration_typical_min  speed_kmh  speed_typical_kmh  delay_ratio
#> 0        5.134        10.949                11.484     28.132             26.823        0.953
```

```python
both = pd.concat([od_1.assign(od_pair="JKIA → CBD"),
                  od_2.assign(od_pair="Westlands → CBD")])
print(both[["od_pair", "distance_km", "duration_min", "speed_kmh", "delay_ratio"]])
```

```
#>            od_pair  distance_km  duration_min  speed_kmh  delay_ratio
#> 0       JKIA → CBD       16.872        29.920     33.835        0.911
#> 0  Westlands → CBD        5.134        10.949     28.132        0.953
```

### O-D pair 1 at different departure times (Monday 9am, 12pm, 3pm)

Use `depart_at` to get travel times for a future departure time. These reflect **typical** traffic for that day and time. We use next Monday:

```python
today = dt.date.today()
next_monday = today + dt.timedelta(days=7 - today.weekday())  # weekday(): 0 = Monday
print(next_monday)
```

```
#> 2026-12-07
```

```python
depart_times = [f"{next_monday}T{t}" for t in ["09:00", "12:00", "15:00"]]

od_1_times = pd.concat([
    summarise_route(get_route(jkia, cbd, depart_at=t)).assign(depart_at=t)
    for t in depart_times
])
print(od_1_times[["depart_at", "distance_km", "duration_min", "speed_kmh"]])
```

```
#>           depart_at  distance_km  duration_min  speed_kmh
#> 0  2026-12-07T09:00       18.058        37.477     28.910
#> 0  2026-12-07T12:00       18.058        32.667     33.168
#> 0  2026-12-07T15:00       18.058        31.631     34.254
```

### Avoiding toll roads

Parameters that change the route also change travel times. For example, `exclude="toll"` avoids toll roads such as the Nairobi Expressway, which links JKIA and the CBD:

```python
route_1_no_toll = get_route(jkia, cbd, exclude="toll")

tolls = pd.concat([summarise_route(route_1).assign(route="Fastest route"),
                   summarise_route(route_1_no_toll).assign(route="Avoiding tolls")])
print(tolls[["route", "distance_km", "duration_min", "speed_kmh"]])
```

```
#>             route  distance_km  duration_min  speed_kmh
#> 0   Fastest route       16.872         29.92     33.835
#> 0  Avoiding tolls       17.417         31.67     32.998
```

### Other parameters to try

- **Profile**: `get_route(westlands, cbd, profile="driving")` — routing without live traffic; `"walking"` and `"cycling"` also work.
- **Avoid road types**: `exclude` also accepts `motorway`, `ferry` and `unpaved`, among others.
- **Routes with more stops**: the API accepts up to 25 coordinates separated by `;`.
- **Congestion along the route**: add `"annotations": "congestion,speed,distance"` to `params` with `overview="full"` to get values for each segment of the route.
- **Many O-D pairs at once**: the [Matrix API](https://docs.mapbox.com/api/navigation/matrix/) returns travel times between many origins and destinations (up to 10 coordinates with `driving-traffic`; billed per O-D pair). For example:

```python
coords = ";".join(f"{lon},{lat}" for lon, lat in [jkia, westlands, cbd])
resp = requests.get(
    f"https://api.mapbox.com/directions-matrix/v1/mapbox/driving-traffic/{coords}",
    params={"access_token": MAPBOX_TOKEN, "sources": "0;1", "destinations": "2",
            "annotations": "duration,distance"},
    timeout=30,
).json()
print("Durations (min):", [[round(d / 60, 1) for d in row] for row in resp["durations"]])
print("Distances (km):", [[round(d / 1000, 1) for d in row] for row in resp["distances"]])
```

```
#> Durations (min): [[26.2], [11.8]]
#> Distances (km): [[17.2], [5.2]]
```

## 4. Traffic levels

### Get the boundary of Nairobi

We use the boundary of Nairobi County from [GADM](https://gadm.org/) (version 4.1). In Kenya, counties are GADM level 1:

```python
gadm_url = "https://geodata.ucdavis.edu/gadm/gadm4.1/gpkg/gadm41_KEN.gpkg"
gadm_path = os.path.join(tempfile.gettempdir(), "gadm41_KEN.gpkg")
if not os.path.exists(gadm_path):
    with open(gadm_path, "wb") as f:
        f.write(requests.get(gadm_url, timeout=120).content)

ken_adm1 = gpd.read_file(gadm_path, layer="ADM_ADM_1")
nairobi = ken_adm1[ken_adm1["NAME_1"] == "Nairobi"]
print(nairobi["NAME_1"].tolist())
```

```
#> ['Nairobi']
```

### Extract traffic levels

Traffic data come as [vector tiles](https://docs.mapbox.com/api/maps/vector-tiles/): the map is split into square tiles indexed by zoom level (`z`) and position (`x`, `y`). We (1) list the tiles covering Nairobi, (2) download each tile, and (3) convert the features to geographic coordinates. **Zoom level** sets the detail: at zoom 14, each tile covers about 2.4 × 2.4 km near the equator. Higher zooms return more detail but need more tiles (and requests). Nairobi County needs about 300 tiles at zoom 14, which takes a minute or two.

```python
def get_traffic_tile(tile):
    url = (f"https://api.mapbox.com/v4/mapbox.mapbox-traffic-v1/"
           f"{tile.z}/{tile.x}/{tile.y}.vector.pbf")
    resp = requests.get(url, params={"access_token": MAPBOX_TOKEN}, timeout=30)
    if resp.status_code != 200 or not resp.content:
        return None
    layers = mapbox_vector_tile.decode(resp.content)
    if "traffic" not in layers:
        return None
    layer = layers["traffic"]

    # Tile coordinates run from 0 to `extent` (4096) within the tile;
    # convert them to Web Mercator coordinates
    left, bottom, right, top = mercantile.xy_bounds(tile)
    extent = layer["extent"]
    def to_mercator(xy):
        return np.column_stack([left + (right - left) * xy[:, 0] / extent,
                                bottom + (top - bottom) * xy[:, 1] / extent])

    rows = [{**feat["properties"],
             "geometry": shapely.transform(shape(feat["geometry"]), to_mercator)}
            for feat in layer["features"]]
    return gpd.GeoDataFrame(rows, geometry="geometry", crs="EPSG:3857")


def get_traffic(polygon_gdf, zoom=14):
    west, south, east, north = polygon_gdf.to_crs(4326).total_bounds
    tiles = list(mercantile.tiles(west, south, east, north, zooms=zoom))
    print(f"Querying {len(tiles)} tiles at zoom {zoom}")
    tile_data = [get_traffic_tile(t) for t in tiles]
    traffic = pd.concat([d for d in tile_data if d is not None], ignore_index=True)
    traffic = gpd.GeoDataFrame(traffic, geometry="geometry", crs="EPSG:3857").to_crs(4326)
    # Tiles group road pieces with the same attributes into one MultiLineString;
    # split them into individual segments
    return traffic.explode(index_parts=False).reset_index(drop=True)
```

```python
traffic = get_traffic(nairobi, zoom=14)

# Keep roads within Nairobi and compute segment lengths (in UTM zone 37S, meters)
traffic_nbo = gpd.clip(traffic, nairobi)
traffic_nbo = traffic_nbo[traffic_nbo.geom_type.isin(["LineString", "MultiLineString"])].copy()
traffic_nbo["congestion"] = pd.Categorical(traffic_nbo["congestion"],
                                             categories=["low", "moderate", "heavy", "severe"])
traffic_nbo["length_km"] = traffic_nbo.to_crs(32737).length / 1000

print(traffic_nbo[["class", "congestion", "length_km"]].head())
```

```
#> Querying 294 tiles at zoom 14
#>          class congestion  length_km
#> 27414   street        low      0.378
#> 27416   street        low      0.378
#> 27209  service        low      0.125
#> 27210  service        low      0.125
#> 27207  service        low      0.020
```

Each row is a road segment with its road `class` (e.g., `primary`, `street`) and `congestion` level. Two-way roads have one segment for each direction.

### Map of traffic levels

Most road length is residential streets, which would hide the main roads on a map. So we color major roads by congestion and show other roads in gray (drawing the most congested segments last, so they are on top):

```python
congestion_colors = {"low": "#2DC937", "moderate": "#E7B416",
                     "heavy": "#DB7B2B", "severe": "#8B0000"}
legend = [Line2D([0], [0], color=c, lw=2, label=k) for k, c in congestion_colors.items()]

major_classes = ["motorway", "motorway_link", "trunk", "trunk_link",
                 "primary", "primary_link", "secondary", "tertiary"]
is_major = traffic_nbo["class"].isin(major_classes)
major_roads = traffic_nbo[is_major].sort_values("congestion")
other_roads = traffic_nbo[~is_major]

fig, ax = plt.subplots(figsize=(8, 7))
nairobi.plot(ax=ax, color="#f7f7f7", edgecolor="gray")
other_roads.plot(ax=ax, color="lightgray", linewidth=0.1)
major_roads.plot(ax=ax, color=major_roads["congestion"].map(congestion_colors).astype(str),
                 linewidth=0.6)
ax.legend(handles=legend, title="Congestion", loc="lower right")
ax.set_title(f"Live traffic levels in Nairobi (major roads)\nRetrieved {dt.datetime.now():%Y-%m-%d %H:%M}")
ax.set_axis_off()
plt.show()
```

![](figures/py-fig-1.png)

### Analysis 1: Congestion by road type

What share of road length is congested, by type of road?

```python
road_types = {
    "motorway": "Motorway/trunk", "motorway_link": "Motorway/trunk",
    "trunk": "Motorway/trunk", "trunk_link": "Motorway/trunk",
    "primary": "Primary", "primary_link": "Primary",
    "secondary": "Secondary", "tertiary": "Tertiary",
}
type_order = ["Motorway/trunk", "Primary", "Secondary", "Tertiary", "Street/other"]
traffic_nbo["road_type"] = pd.Categorical(
    traffic_nbo["class"].map(road_types).fillna("Street/other"), categories=type_order)

congestion_by_type = (traffic_nbo
                      .pivot_table(index="road_type", columns="congestion", values="length_km",
                                   aggfunc="sum", observed=False, fill_value=0))
congestion_by_type = congestion_by_type.div(congestion_by_type.sum(axis=1), axis=0)

print((congestion_by_type["heavy"] + congestion_by_type["severe"])
      .rename("share_heavy_or_severe").dropna())

ax = congestion_by_type.plot(kind="bar", stacked=True, figsize=(8, 4.5), rot=0,
                             color=[congestion_colors[c] for c in congestion_by_type.columns])
ax.set_xlabel("")
ax.set_ylabel("Share of road length")
ax.set_title("Congestion by road type")
ax.legend(title="Congestion", bbox_to_anchor=(1, 1))
plt.tight_layout()
plt.show()
```

```
#> road_type
#> Motorway/trunk    7.606e-04
#> Primary           0.000e+00
#> Secondary         0.000e+00
#> Tertiary          0.000e+00
#> Street/other      7.356e-06
#> Name: share_heavy_or_severe, dtype: float64
```

![](figures/py-fig-2.png)

### Analysis 2: Congestion by distance from the city center

Is congestion concentrated near the CBD?

```python
center = gpd.GeoSeries([Point(cbd)], crs=4326).to_crs(32737).iloc[0]
traffic_nbo["dist_center_km"] = traffic_nbo.to_crs(32737).centroid.distance(center) / 1000
traffic_nbo["dist_band"] = pd.cut(traffic_nbo["dist_center_km"], bins=range(0, 17, 2))

traffic_nbo["heavy_severe_km"] = traffic_nbo["length_km"].where(
    traffic_nbo["congestion"].isin(["heavy", "severe"]), 0)
congestion_by_dist = (traffic_nbo
                      .groupby("dist_band", observed=True)[["length_km", "heavy_severe_km"]].sum()
                      .assign(share_heavy_or_severe=lambda d: d["heavy_severe_km"] / d["length_km"]))
print(congestion_by_dist)

ax = congestion_by_dist["share_heavy_or_severe"].plot(kind="bar", color="#DB7B2B",
                                                      figsize=(8, 4), rot=0)
ax.set_xlabel("Distance from the CBD (km)")
ax.set_ylabel("Share of road length heavy/severe")
plt.tight_layout()
plt.show()
```

```
#>            length_km  heavy_severe_km  share_heavy_or_severe
#> dist_band                                                   
#> (0, 2]       552.579            0.000              0.000e+00
#> (2, 4]      1415.361            0.000              0.000e+00
#> (4, 6]      1641.694            0.000              0.000e+00
#> (6, 8]      2168.184            0.005              2.494e-06
#> (8, 10]     2611.374            0.000              0.000e+00
#> (10, 12]    2231.179            0.240              1.078e-04
#> (12, 14]    1866.745            0.076              4.046e-05
#> (14, 16]    1281.135            0.008              6.026e-06
```

![](figures/py-fig-3.png)

## 5. Combining O-D and traffic levels

O-D queries tell us *how long* a trip takes; traffic levels tell us *where* the congestion is. Combining them shows where along a route the delays come from. Here we get the full route geometry for JKIA → CBD, download traffic tiles covering the route, and keep the traffic segments along it. This also shows that `get_traffic()` works for any area — not only administrative boundaries.

```python
route_1_full = get_route(jkia, cbd, overview="full")
route_line = gpd.GeoSeries([LineString(route_1_full["geometry"]["coordinates"])], crs=4326)

# 20-meter buffer around the route (buffer in UTM zone 37S, in meters)
route_buffer = route_line.to_crs(32737).buffer(20).to_crs(4326)

# Traffic tiles covering the route, and segments within the buffer
traffic_route_area = get_traffic(gpd.GeoDataFrame(geometry=route_buffer), zoom=14)
traffic_route_area["congestion"] = pd.Categorical(traffic_route_area["congestion"],
                                                  categories=["low", "moderate", "heavy", "severe"])
traffic_on_route = gpd.clip(traffic_route_area, route_buffer).copy()
traffic_on_route["length_km"] = traffic_on_route.to_crs(32737).length / 1000
# Drop short pieces of cross streets that only touch the buffer
traffic_on_route = traffic_on_route[traffic_on_route["length_km"] > 0.05]

route_congestion = traffic_on_route.groupby("congestion", observed=False)["length_km"].sum()
print(pd.DataFrame({"length_km": route_congestion,
                    "share": route_congestion / route_congestion.sum()}))

print(summarise_route(route_1_full)[["duration_min", "duration_typical_min", "delay_ratio"]])

fig, ax = plt.subplots(figsize=(8, 7))
traffic_route_area.plot(ax=ax, color="lightgray", linewidth=0.3)
route_line.plot(ax=ax, color="black", linewidth=4)
traffic_on_route.plot(ax=ax, color=traffic_on_route["congestion"].map(congestion_colors).astype(str),
                      linewidth=2)
ax.legend(handles=legend, title="Congestion", loc="lower right")
ax.set_title("Traffic levels along the JKIA → CBD route")
ax.set_axis_off()
plt.show()
```

```
#> Querying 18 tiles at zoom 14
#>             length_km  share
#> congestion                  
#> low            53.645  0.995
#> moderate        0.279  0.005
#> heavy           0.000  0.000
#> severe          0.000  0.000
#>    duration_min  duration_typical_min  delay_ratio
#> 0        30.018                32.823        0.915
```

![](figures/py-fig-4.png)

Note: segments for both directions of a road fall in the buffer. To focus on one direction, compare each segment's bearing with the route's direction.

## 6. Exercise: your city

1. **Pick a city** and find coordinates (in Google Maps, right-click a location to copy `latitude, longitude` — remember Mapbox needs `longitude, latitude`).
2. **Choose two O-D pairs**: one near the city center, one from further away into the center.
3. **Build a travel profile**: for each O-D pair, query travel times for every hour of a day (e.g., next Monday) and plot how speed changes by hour. Starter code:

```python
origin_1    = (LON, LAT)  # near the center
origin_2    = (LON, LAT)  # further out
destination = (LON, LAT)  # city center

rows = []
for od_pair, origin in {"Center": origin_1, "Outer": origin_2}.items():
    for hour in range(24):
        route = get_route(origin, destination, depart_at=f"{next_monday}T{hour:02d}:00")
        rows.append(summarise_route(route).assign(od_pair=od_pair, hour=hour))
profile = pd.concat(rows)

profile.pivot(index="hour", columns="od_pair", values="speed_kmh").plot()
plt.xlabel("Departure hour")
plt.ylabel("Speed (km/h)")
plt.show()
```

4. **Extract traffic levels** for the city (get a boundary from GADM: change `KEN` in the URL to your country's ISO3 code; cities are level 1 or 2 depending on the country — check names with, e.g., `ken_adm1["NAME_1"].unique()`) and repeat the analyses from [Section 4](#4-traffic-levels): a map, congestion by road type, and congestion by distance from the center.
5. **Combine**: map traffic levels along one of your O-D routes ([Section 5](#5-combining-o-d-and-traffic-levels)).

**Discussion:** How do travel times on the two routes differ by time of day? Where is congestion concentrated? What research or policy questions could you answer by collecting these data regularly?
