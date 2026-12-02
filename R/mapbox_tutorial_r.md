

# Analyzing Mobility with Mapbox Data (R)

This tutorial shows how to collect and analyze two types of mobility data from Mapbox, using **Nairobi, Kenya** as an example:

1. **Origin–destination (O-D) travel times** from the [Directions API](https://docs.mapbox.com/api/navigation/directions/): travel time, distance and route between two points, under live traffic or at a future departure time (typical traffic).
2. **Traffic levels** from the [Mapbox Traffic v1 tileset](https://docs.mapbox.com/data/tilesets/reference/mapbox-traffic-v1/): live congestion (`low`, `moderate`, `heavy`, `severe`) for road segments across an entire area.

A [Python version](../python/mapbox_tutorial_python.md) of this tutorial does the same steps.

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

### Store the token

The safest option is to store the token in your `.Renviron` file so it never appears in your code:


``` r
# Opens .Renviron; add a line:  MAPBOX_TOKEN=pk.your_token_here
# Save the file and restart R.
usethis::edit_r_environ()
```


``` r
token <- Sys.getenv("MAPBOX_TOKEN")

# Alternatively, paste the token directly (but don't share or commit it!):
# token <- "pk.YOUR_TOKEN_HERE"
```

### Try it in your browser first

Every request is just a URL. Paste this into a browser (replacing `YOUR_TOKEN`) to see the raw JSON response for a trip from Jomo Kenyatta International Airport (JKIA) to the Nairobi CBD:

```
https://api.mapbox.com/directions/v5/mapbox/driving-traffic/36.9278,-1.3192;36.8233,-1.2884?access_token=YOUR_TOKEN
```

Note that coordinates are given as **longitude,latitude**, and origin and destination are separated by `;`.

### Load packages


``` r
install.packages(c("httr2", "dplyr", "purrr", "tidyr", "ggplot2",
                   "sf", "mapboxapi", "geodata"))
```


``` r
library(httr2)     # API requests
library(dplyr)     # data wrangling
library(purrr)     # loops
library(tidyr)     # reshaping
library(ggplot2)   # figures
library(sf)        # spatial data
library(mapboxapi) # Mapbox R package (traffic tiles)
library(geodata)   # administrative boundaries (GADM)
```

## 3. Origin–destination travel times

### Define locations


``` r
# Coordinates: c(longitude, latitude)
jkia      <- c(36.9278, -1.3192)  # Jomo Kenyatta International Airport (JKIA)
westlands <- c(36.8025, -1.2615)  # Westlands
cbd       <- c(36.8233, -1.2884)  # Nairobi CBD (Kenyatta International Convention Centre)
```

### A function to query the Directions API

The function builds the URL, sends the request, and returns the first (recommended) route. Key parameters:

- `profile`: `driving-traffic` (uses traffic), `driving` (no live traffic), `walking`, or `cycling`.
- `depart_at`: departure time in local time at the origin, formatted `YYYY-MM-DDThh:mm`. Leave as `NULL` for **live** traffic. Must be now or in the future.
- `overview`: `"false"` returns no route geometry; `"full"` returns the full route line.
- Other API parameters can be added too (e.g., `exclude = "toll"`).


``` r
get_route <- function(origin, destination,
                      profile = "driving-traffic",
                      depart_at = NULL,
                      overview = "false",
                      ...) {
  coords <- paste0(origin[1], ",", origin[2], ";",
                   destination[1], ",", destination[2])
  url <- paste0("https://api.mapbox.com/directions/v5/mapbox/",
                profile, "/", coords)

  resp <- request(url) |>
    req_url_query(access_token = token,
                  depart_at    = depart_at,   # NULL values are dropped
                  overview     = overview,
                  geometries   = "geojson",
                  ...) |>                     # other parameters, e.g. exclude = "toll"
    req_perform()

  resp_body_json(resp)$routes[[1]]
}
```

A second function turns a route into a one-row table and **computes speed from duration and distance**:


``` r
summarise_route <- function(route) {
  typical <- if (is.null(route$duration_typical)) NA else route$duration_typical
  tibble(
    distance_km         = route$distance / 1000,
    duration_min        = route$duration / 60,
    duration_typical_min = typical / 60,
    speed_kmh           = (route$distance / 1000) / (route$duration / 3600),
    speed_typical_kmh   = (route$distance / 1000) / (typical / 3600),
    delay_ratio         = route$duration / typical  # > 1: slower than typical
  )
}
```

### O-D pair 1: JKIA → CBD (live traffic)


``` r
route_1 <- get_route(jkia, cbd)
od_1 <- summarise_route(route_1)
od_1
```

```
#> # A tibble: 1 × 6
#>   distance_km duration_min duration_typical_min speed_kmh speed_typical_kmh delay_ratio
#>         <dbl>        <dbl>                <dbl>     <dbl>             <dbl>       <dbl>
#> 1        16.9         29.9                 32.8      33.9              30.8       0.910
```

`duration` reflects current (live) traffic, while `duration_typical` is the travel time under typical conditions for this time of day and day of week.

### O-D pair 2: Westlands → CBD (live traffic)


``` r
route_2 <- get_route(westlands, cbd)
od_2 <- summarise_route(route_2)
od_2
```

```
#> # A tibble: 1 × 6
#>   distance_km duration_min duration_typical_min speed_kmh speed_typical_kmh delay_ratio
#>         <dbl>        <dbl>                <dbl>     <dbl>             <dbl>       <dbl>
#> 1        5.13         10.9                 11.5      28.3              26.8       0.948
```


``` r
bind_rows(
  od_1 |> mutate(od_pair = "JKIA → CBD"),
  od_2 |> mutate(od_pair = "Westlands → CBD")
) |>
  select(od_pair, distance_km, duration_min, speed_kmh, delay_ratio)
```

```
#> # A tibble: 2 × 5
#>   od_pair         distance_km duration_min speed_kmh delay_ratio
#>   <chr>                 <dbl>        <dbl>     <dbl>       <dbl>
#> 1 JKIA → CBD            16.9          29.9      33.9       0.910
#> 2 Westlands → CBD        5.13         10.9      28.3       0.948
```

### O-D pair 1 at different departure times (Monday 9am, 12pm, 3pm)

Use `depart_at` to get travel times for a future departure time. These reflect **typical** traffic for that day and time. We use next Monday:


``` r
today       <- Sys.Date()
next_monday <- today + (8 - as.integer(format(today, "%u")))  # %u: 1 = Monday
next_monday
```

```
#> [1] "2026-12-07"
```


``` r
depart_times <- paste0(next_monday, "T", c("09:00", "12:00", "15:00"))

od_1_times <- map(depart_times, function(t) {
  get_route(jkia, cbd, depart_at = t) |>
    summarise_route() |>
    mutate(depart_at = t)
}) |>
  bind_rows()

od_1_times |>
  select(depart_at, distance_km, duration_min, speed_kmh)
```

```
#> # A tibble: 3 × 4
#>   depart_at        distance_km duration_min speed_kmh
#>   <chr>                  <dbl>        <dbl>     <dbl>
#> 1 2026-12-07T09:00        18.1         37.5      28.9
#> 2 2026-12-07T12:00        18.1         32.7      33.2
#> 3 2026-12-07T15:00        18.1         31.6      34.3
```

### Avoiding toll roads

Parameters that change the route also change travel times. For example, `exclude = "toll"` avoids toll roads such as the Nairobi Expressway, which links JKIA and the CBD:


``` r
route_1_no_toll <- get_route(jkia, cbd, exclude = "toll")

bind_rows(
  summarise_route(route_1)         |> mutate(route = "Fastest route"),
  summarise_route(route_1_no_toll) |> mutate(route = "Avoiding tolls")
) |>
  select(route, distance_km, duration_min, speed_kmh)
```

```
#> # A tibble: 2 × 4
#>   route          distance_km duration_min speed_kmh
#>   <chr>                <dbl>        <dbl>     <dbl>
#> 1 Fastest route         16.9         29.9      33.9
#> 2 Avoiding tolls        17.4         31.7      33.0
```

### Other parameters to try

- **Profile**: `get_route(westlands, cbd, profile = "driving")` — routing without live traffic; `"walking"` and `"cycling"` also work.
- **Avoid road types**: `exclude` also accepts `motorway`, `ferry` and `unpaved`, among others.
- **Routes with more stops**: the API accepts up to 25 coordinates separated by `;`.
- **Congestion along the route**: add `annotations = "congestion,speed,distance"` with `overview = "full"` to get values for each segment of the route.
- **Many O-D pairs at once**: the [Matrix API](https://docs.mapbox.com/api/navigation/matrix/) returns travel times between many origins and destinations (up to 10 coordinates with `driving-traffic`; billed per O-D pair).

### Using the `mapboxapi` package

The [`mapboxapi`](https://walker-data.com/mapboxapi/) package wraps these APIs. `mb_directions()` returns the route as an `sf` line and `mb_matrix()` returns a travel-time matrix (in minutes):


``` r
route_sf <- mb_directions(origin = westlands, destination = cbd,
                          profile = "driving-traffic",
                          access_token = token)
route_sf
```

```
#> Simple feature collection with 1 feature and 2 fields
#> Geometry type: LINESTRING
#> Dimension:     XY
#> Bounding box:  xmin: 36.80178 ymin: -1.289252 xmax: 36.8231 ymax: -1.259019
#> Geodetic CRS:  WGS 84
#>                         geometry distance duration
#> 1 LINESTRING (36.8025 -1.2615... 5.133712 10.89043
```

``` r
mb_matrix(origins = list(jkia, westlands), destinations = list(cbd),
          profile = "driving-traffic", access_token = token)
```

```
#>          [,1]
#> [1,] 26.23667
#> [2,] 11.80667
```

The functions in this tutorial call the API directly so that we also get `duration_typical`, which shows how live conditions compare with typical conditions.

## 4. Traffic levels

### Get the boundary of Nairobi

We use the boundary of Nairobi County from [GADM](https://gadm.org/) via the `geodata` package. In Kenya, counties are GADM level 1:


``` r
ken_adm1 <- gadm("KEN", level = 1, path = tempdir()) |> st_as_sf()

nairobi <- ken_adm1 |> filter(NAME_1 == "Nairobi")
nairobi$NAME_1
```

```
#> [1] "Nairobi"
```

### Extract traffic levels

Traffic data come as vector tiles. `get_vector_tiles()` downloads all tiles covering the boundary's bounding box and combines them. **Zoom level** sets the detail: at zoom 14, each tile covers about 2.4 × 2.4 km near the equator. Higher zooms return more detail but need more tiles (and requests). Nairobi County needs about 300 tiles at zoom 14, which takes a minute or two.


``` r
traffic_tiles <- get_vector_tiles(
  tileset_id   = "mapbox.mapbox-traffic-v1",
  location     = nairobi,
  zoom         = 14,
  access_token = token
)

traffic <- traffic_tiles$traffic

# Tiles group road pieces with the same attributes into one MULTILINESTRING;
# split them into individual segments
traffic <- traffic |>
  st_cast("MULTILINESTRING") |>
  st_cast("LINESTRING")

# Keep roads within Nairobi and compute segment lengths
traffic_nbo <- traffic |>
  st_transform(st_crs(nairobi)) |>
  st_intersection(st_geometry(nairobi)) |>
  mutate(congestion = factor(congestion,
                             levels = c("low", "moderate", "heavy", "severe")))

traffic_nbo$length_km <- as.numeric(st_length(traffic_nbo)) / 1000

traffic_nbo |>
  st_drop_geometry() |>
  select(class, congestion, length_km) |>
  head()
```

```
#>          class congestion length_km
#> 51.96  service        low 0.1027496
#> 51.97  service        low 0.1027496
#> 51.98  service        low 0.6276961
#> 51.99  service        low 0.2778304
#> 51.100 service        low 0.6276961
#> 51.116 service        low 0.1245570
```

Each row is a road segment with its road `class` (e.g., `primary`, `street`) and `congestion` level. Two-way roads have one segment for each direction.

### Map of traffic levels

Most road length is residential streets, which would hide the main roads on a map. So we color major roads by congestion and show other roads in gray (drawing the most congested segments last, so they are on top):


``` r
congestion_colors <- c(low = "#2DC937", moderate = "#E7B416",
                       heavy = "#DB7B2B", severe = "#8B0000")

major_classes <- c("motorway", "motorway_link", "trunk", "trunk_link",
                   "primary", "primary_link", "secondary", "tertiary")
major_roads <- traffic_nbo |> filter(class %in% major_classes) |> arrange(congestion)
other_roads <- traffic_nbo |> filter(!class %in% major_classes)

ggplot() +
  geom_sf(data = nairobi, fill = "gray97", color = "gray50") +
  geom_sf(data = other_roads, color = "gray80", linewidth = 0.1) +
  geom_sf(data = major_roads, aes(color = congestion), linewidth = 0.5) +
  scale_color_manual(values = congestion_colors, drop = FALSE) +
  labs(title = "Live traffic levels in Nairobi (major roads)",
       subtitle = paste("Retrieved", format(Sys.time(), "%Y-%m-%d %H:%M %Z")),
       color = "Congestion") +
  theme_void()
```

![plot of chunk traffic_map](figures/traffic_map-1.png)

### Analysis 1: Congestion by road type

What share of road length is congested, by type of road?


``` r
traffic_nbo <- traffic_nbo |>
  mutate(road_type = case_when(
    class %in% c("motorway", "motorway_link", "trunk", "trunk_link") ~ "Motorway/trunk",
    class %in% c("primary", "primary_link")                         ~ "Primary",
    class == "secondary"                                            ~ "Secondary",
    class == "tertiary"                                             ~ "Tertiary",
    TRUE                                                            ~ "Street/other"
  ),
  road_type = factor(road_type, levels = c("Motorway/trunk", "Primary", "Secondary",
                                           "Tertiary", "Street/other")))

congestion_by_type <- traffic_nbo |>
  st_drop_geometry() |>
  group_by(road_type, congestion) |>
  summarise(length_km = sum(length_km), .groups = "drop") |>
  group_by(road_type) |>
  mutate(share = length_km / sum(length_km)) |>
  ungroup()

congestion_by_type |>
  filter(congestion %in% c("heavy", "severe")) |>
  group_by(road_type) |>
  summarise(share_heavy_or_severe = sum(share))
```

```
#> # A tibble: 2 × 2
#>   road_type      share_heavy_or_severe
#>   <fct>                          <dbl>
#> 1 Motorway/trunk            0.000742  
#> 2 Street/other              0.00000733
```

``` r
ggplot(congestion_by_type, aes(x = road_type, y = share, fill = congestion)) +
  geom_col() +
  scale_fill_manual(values = congestion_colors) +
  scale_y_continuous(labels = scales::percent) +
  labs(x = NULL, y = "Share of road length", fill = "Congestion",
       title = "Congestion by road type") +
  theme_minimal()
```

![plot of chunk congestion_by_road_type](figures/congestion_by_road_type-1.png)

### Analysis 2: Congestion by distance from the city center

Is congestion concentrated near the CBD?


``` r
center <- st_sfc(st_point(cbd), crs = 4326)

segment_centroids <- st_centroid(st_geometry(traffic_nbo))
traffic_nbo$dist_center_km <- as.numeric(st_distance(segment_centroids, center)) / 1000
traffic_nbo$dist_band      <- cut(traffic_nbo$dist_center_km, breaks = seq(0, 16, by = 2))

congestion_by_dist <- traffic_nbo |>
  st_drop_geometry() |>
  filter(!is.na(dist_band)) |>
  group_by(dist_band) |>
  summarise(road_km = sum(length_km),
            share_heavy_or_severe = sum(length_km[congestion %in% c("heavy", "severe")]) /
                                    sum(length_km))
congestion_by_dist
```

```
#> # A tibble: 8 × 3
#>   dist_band road_km share_heavy_or_severe
#>   <fct>       <dbl>                 <dbl>
#> 1 (0,2]        554.            0         
#> 2 (2,4]       1423.            0         
#> 3 (4,6]       1659.            0         
#> 4 (6,8]       2183.            0.00000247
#> 5 (8,10]      2644.            0         
#> 6 (10,12]     2259.            0.000106  
#> 7 (12,14]     1885.            0.0000400 
#> 8 (14,16]     1293.            0.00000600
```

``` r
ggplot(congestion_by_dist, aes(x = dist_band, y = share_heavy_or_severe)) +
  geom_col(fill = "#DB7B2B") +
  scale_y_continuous(labels = scales::percent) +
  labs(x = "Distance from the CBD (km)",
       y = "Share of road length heavy/severe") +
  theme_minimal()
```

![plot of chunk congestion_by_distance](figures/congestion_by_distance-1.png)

## 5. Combining O-D and traffic levels

O-D queries tell us *how long* a trip takes; traffic levels tell us *where* the congestion is. Combining them shows where along a route the delays come from. Here we get the full route geometry for JKIA → CBD, download traffic tiles covering the route, and keep the traffic segments along it. This also shows that `get_vector_tiles()` accepts any `sf` object as the location — not only administrative boundaries.


``` r
route_1_full <- get_route(jkia, cbd, overview = "full")

route_line <- st_sfc(
  st_linestring(do.call(rbind, lapply(route_1_full$geometry$coordinates, unlist))),
  crs = 4326
)

# 20-meter buffer around the route (buffer in UTM zone 37S, in meters)
route_buffer <- route_line |> st_transform(32737) |> st_buffer(20) |> st_transform(4326)

# Traffic tiles covering the route
traffic_route_area <- get_vector_tiles(
  tileset_id   = "mapbox.mapbox-traffic-v1",
  location     = st_sf(geometry = route_buffer),
  zoom         = 14,
  access_token = token
)$traffic |>
  st_cast("MULTILINESTRING") |>
  st_cast("LINESTRING") |>
  mutate(congestion = factor(congestion,
                             levels = c("low", "moderate", "heavy", "severe")))

# Traffic segments within the buffer
traffic_on_route <- st_intersection(traffic_route_area, route_buffer)
traffic_on_route$length_km <- as.numeric(st_length(traffic_on_route)) / 1000
# Drop short pieces of cross streets that only touch the buffer
traffic_on_route <- traffic_on_route |> filter(length_km > 0.05)

traffic_on_route |>
  st_drop_geometry() |>
  group_by(congestion) |>
  summarise(length_km = sum(length_km)) |>
  mutate(share = length_km / sum(length_km))
```

```
#> # A tibble: 2 × 3
#>   congestion length_km   share
#>   <fct>          <dbl>   <dbl>
#> 1 low           53.7   0.995  
#> 2 moderate       0.279 0.00516
```

``` r
summarise_route(route_1_full) |> select(duration_min, duration_typical_min, delay_ratio)
```

```
#> # A tibble: 1 × 3
#>   duration_min duration_typical_min delay_ratio
#>          <dbl>                <dbl>       <dbl>
#> 1         29.9                 32.8       0.911
```

``` r
ggplot() +
  geom_sf(data = traffic_route_area, color = "gray80", linewidth = 0.2) +
  geom_sf(data = route_line, color = "black", linewidth = 2.5) +
  geom_sf(data = traffic_on_route, aes(color = congestion), linewidth = 1.2) +
  scale_color_manual(values = congestion_colors, drop = FALSE) +
  labs(title = "Traffic levels along the JKIA → CBD route",
       color = "Congestion") +
  theme_void()
```

![plot of chunk combine_route_traffic](figures/combine_route_traffic-1.png)

Note: segments for both directions of a road fall in the buffer. To focus on one direction, compare each segment's bearing with the route's direction.

## 6. Exercise: your city

1. **Pick a city** and find coordinates (in Google Maps, right-click a location to copy `latitude, longitude` — remember Mapbox needs `longitude, latitude`).
2. **Choose two O-D pairs**: one near the city center, one from further away into the center.
3. **Build a travel profile**: for each O-D pair, query travel times for every hour of a day (e.g., next Monday) and plot how speed changes by hour. Starter code:


``` r
origin_1      <- c(LON, LAT)  # near the center
origin_2      <- c(LON, LAT)  # further out
destination   <- c(LON, LAT)  # city center

hours <- sprintf("%02d:00", 0:23)

profile <- map(c("Center" = 1, "Outer" = 2), function(i) {
  origin <- list(origin_1, origin_2)[[i]]
  map(hours, function(h) {
    get_route(origin, destination, depart_at = paste0(next_monday, "T", h)) |>
      summarise_route() |>
      mutate(hour = as.integer(substr(h, 1, 2)))
  }) |> bind_rows()
}) |>
  bind_rows(.id = "od_pair")

ggplot(profile, aes(x = hour, y = speed_kmh, color = od_pair)) +
  geom_line() +
  labs(x = "Departure hour", y = "Speed (km/h)", color = "O-D pair") +
  theme_minimal()
```

4. **Extract traffic levels** for the city (get a boundary with `gadm()` — cities are level 1 or 2 depending on the country; check names with, e.g., `unique(ken_adm1$NAME_1)`) and repeat the analyses from [Section 4](#4-traffic-levels): a map, congestion by road type, and congestion by distance from the center.
5. **Combine**: map traffic levels along one of your O-D routes ([Section 5](#5-combining-o-d-and-traffic-levels)).

**Discussion:** How do travel times on the two routes differ by time of day? Where is congestion concentrated? What research or policy questions could you answer by collecting these data regularly?
