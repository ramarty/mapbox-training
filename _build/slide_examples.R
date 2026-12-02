# Produces figures and numbers for the presentation slides (Brooklyn, NYC).
# Not part of the tutorials (which use Accra). Output: _build/slide_figures/
# Run from the repo root:  Rscript _build/slide_examples.R > _build/slide_log.txt 2>&1
suppressPackageStartupMessages({
  library(httr2); library(dplyr); library(purrr); library(ggplot2); library(sf)
  library(mapboxapi); library(geodata); library(jsonlite)
})

out <- "_build/slide_figures"; dir.create(out, showWarnings = FALSE)
token <- Sys.getenv("MAPBOX_TOKEN")

downtown <- c(-73.9903, 40.6928)  # Brooklyn Borough Hall (Downtown Brooklyn)
gap      <- c(-73.9701, 40.6743)  # Grand Army Plaza
coney    <- c(-73.9812, 40.5772)  # Coney Island (Stillwell Ave)
utm      <- 32618                 # UTM zone 18N

get_route_json <- function(origin, destination, profile = "driving-traffic", depart_at = NULL, overview = "false") {
  url <- paste0("https://api.mapbox.com/directions/v5/mapbox/", profile, "/",
                origin[1], ",", origin[2], ";", destination[1], ",", destination[2])
  request(url) |>
    req_url_query(access_token = token, depart_at = depart_at, overview = overview, geometries = "geojson") |>
    req_perform() |> resp_body_json()
}
summ <- function(r) {
  r <- r$routes[[1]]; typ <- if (is.null(r$duration_typical)) NA else r$duration_typical
  tibble(distance_km = r$distance / 1000, duration_min = r$duration / 60, duration_typical_min = typ / 60,
         speed_kmh = (r$distance / 1000) / (r$duration / 3600), delay_ratio = r$duration / typ)
}
now_ny <- function() format(Sys.time(), "%Y-%m-%d %H:%M %Z", tz = "America/New_York")

# 1. Live O-D for both pairs + raw JSON
cat("Live O-D retrieved at", now_ny(), "\n")
j <- get_route_json(coney, downtown)
writeLines(toJSON(j, auto_unbox = TRUE, pretty = TRUE), file.path(out, "od_response_live.json"))
print(bind_rows(summ(j) |> mutate(od_pair = "Coney Island → Downtown"),
                summ(get_route_json(gap, downtown)) |> mutate(od_pair = "Grand Army Plaza → Downtown")), width = 200)

# 2. Hourly profile next Monday, both pairs
today <- as.Date(format(Sys.time(), tz = "America/New_York"))
next_monday <- today + (8 - as.integer(format(today, "%u")))
cat("next_monday:", format(next_monday), "\n")
pairs <- list("Grand Army Plaza → Downtown" = list(gap, downtown), "Coney Island → Downtown" = list(coney, downtown))
profile <- imap(pairs, function(p, nm) {
  map(0:23, function(h) {
    summ(get_route_json(p[[1]], p[[2]], depart_at = sprintf("%sT%02d:00", next_monday, h))) |>
      mutate(hour = h, od_pair = nm)
  }) |> bind_rows()
}) |> bind_rows()
write.csv(profile, file.path(out, "od_profile.csv"), row.names = FALSE)
print(profile |> filter(hour %in% c(3, 8, 9, 10, 12, 13, 17)), width = 200)

th <- theme_minimal(base_size = 20) + theme(legend.position = "top", panel.grid.minor = element_blank())
g <- ggplot(profile, aes(hour, speed_kmh, color = od_pair)) + geom_line(linewidth = 1.6) + geom_point(size = 2.5) +
  scale_color_manual(values = c("Grand Army Plaza → Downtown" = "#1E7F7A", "Coney Island → Downtown" = "#E48A3C")) +
  scale_x_continuous(breaks = seq(0, 23, 3)) +
  labs(x = "Departure hour (Monday)", y = "Speed (km/h)", color = NULL) + th
ggsave(file.path(out, "od_profile_speed.png"), g, width = 10, height = 6, dpi = 150, bg = "white")

# 3. Traffic tiles for Brooklyn (Kings County)
usa <- gadm("USA", level = 2, path = tempdir()) |> st_as_sf()
bk <- usa |> filter(NAME_1 == "New York", NAME_2 == "Kings") |> st_make_valid()
cat("Brooklyn rows:", nrow(bk), "\n")
tiles <- get_vector_tiles("mapbox.mapbox-traffic-v1", location = bk, zoom = 14, access_token = token)
traffic <- tiles$traffic |> st_cast("MULTILINESTRING") |> st_cast("LINESTRING")
traffic <- traffic |> st_transform(4326) |> st_intersection(st_geometry(bk)) |>
  mutate(congestion = factor(congestion, levels = c("low", "moderate", "heavy", "severe")))
traffic$length_km <- as.numeric(st_length(traffic)) / 1000
cat("Traffic retrieved at", now_ny(), "segments:", nrow(traffic), "km:", round(sum(traffic$length_km)), "\n")
print(round(prop.table(tapply(traffic$length_km, traffic$congestion, sum)), 3))

lon2x <- function(lon, z) floor((lon + 180) / 360 * 2^z)
lat2y <- function(lat, z) floor((1 - log(tan(lat * pi / 180) + 1 / cos(lat * pi / 180)) / pi) / 2 * 2^z)
bb <- st_bbox(bk)
tile_counts <- map_dfr(11:16, function(z) tibble(zoom = z,
  n_tiles = (lon2x(bb["xmax"], z) - lon2x(bb["xmin"], z) + 1) * (lat2y(bb["ymin"], z) - lat2y(bb["ymax"], z) + 1),
  tile_km = 40075 * cos(40.65 * pi / 180) / 2^z))
print(tile_counts)
write.csv(tile_counts, file.path(out, "tile_counts.csv"), row.names = FALSE)

z <- 14
x2lon <- function(x, z) x / 2^z * 360 - 180
y2lat <- function(y, z) atan(sinh(pi * (1 - 2 * y / 2^z))) * 180 / pi
grid <- expand.grid(x = lon2x(bb["xmin"], z):lon2x(bb["xmax"], z), y = lat2y(bb["ymax"], z):lat2y(bb["ymin"], z))
grid_sf <- st_sfc(lapply(seq_len(nrow(grid)), function(i) {
  x <- grid$x[i]; y <- grid$y[i]
  st_polygon(list(rbind(c(x2lon(x, z), y2lat(y, z)), c(x2lon(x + 1, z), y2lat(y, z)), c(x2lon(x + 1, z), y2lat(y + 1, z)),
                        c(x2lon(x, z), y2lat(y + 1, z)), c(x2lon(x, z), y2lat(y, z)))))
}), crs = 4326)

cols <- c(low = "#2DC937", moderate = "#E7B416", heavy = "#DB7B2B", severe = "#8B0000")
# draw congested segments on top; keep a copy of the data
traffic <- traffic |> arrange(congestion)
st_write(traffic, file.path(out, "brooklyn_traffic.gpkg"), delete_dsn = TRUE, quiet = TRUE)
major_classes <- c("motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link", "secondary", "tertiary")
m <- ggplot() + geom_sf(data = bk, fill = "gray97", color = "gray40", linewidth = 0.6) +
  geom_sf(data = traffic |> filter(!class %in% major_classes), color = "gray80", linewidth = 0.1) +
  geom_sf(data = traffic |> filter(class %in% major_classes), aes(color = congestion), linewidth = 0.6) +
  scale_color_manual(values = cols, drop = FALSE) + labs(color = "Congestion") +
  theme_void(base_size = 20) + theme(legend.position = "right")
ggsave(file.path(out, "city_traffic_map.png"), m, width = 10, height = 9, dpi = 160, bg = "white")
m2 <- ggplot() + geom_sf(data = bk, fill = "gray97", color = "gray40", linewidth = 0.6) +
  geom_sf(data = traffic, color = "gray65", linewidth = 0.15) +
  geom_sf(data = grid_sf, fill = NA, color = "#1E7F7A", linewidth = 0.6) + theme_void()
ggsave(file.path(out, "city_tile_grid.png"), m2, width = 8, height = 8, dpi = 150, bg = "white")

traffic <- traffic |> mutate(road_type = factor(case_when(
  class %in% c("motorway", "motorway_link", "trunk", "trunk_link") ~ "Motorway/\ntrunk",
  class %in% c("primary", "primary_link") ~ "Primary", class == "secondary" ~ "Secondary",
  class == "tertiary" ~ "Tertiary", TRUE ~ "Street/\nother"),
  levels = c("Motorway/\ntrunk", "Primary", "Secondary", "Tertiary", "Street/\nother")))
cbt <- traffic |> st_drop_geometry() |> group_by(road_type, congestion) |> summarise(km = sum(length_km), .groups = "drop") |>
  group_by(road_type) |> mutate(share = km / sum(km)) |> ungroup()
print(cbt, n = 50)
b <- ggplot(cbt, aes(road_type, share, fill = congestion)) + geom_col() + scale_fill_manual(values = cols) +
  scale_y_continuous(labels = scales::percent) + labs(x = NULL, y = "Share of road length", fill = NULL) + th
ggsave(file.path(out, "city_congestion_by_type.png"), b, width = 10, height = 6.5, dpi = 150, bg = "white")

# 4. Combine: Coney Island -> Downtown route + traffic tiles along it
rj <- get_route_json(coney, downtown, overview = "full")
cat("Route retrieved at", now_ny(), "\n"); print(summ(rj))
line <- st_sfc(st_linestring(do.call(rbind, lapply(rj$routes[[1]]$geometry$coordinates, unlist))), crs = 4326)
buf <- line |> st_transform(utm) |> st_buffer(20) |> st_transform(4326)
route_area <- get_vector_tiles("mapbox.mapbox-traffic-v1", location = st_sf(geometry = buf), zoom = 14, access_token = token)$traffic |>
  st_cast("MULTILINESTRING") |> st_cast("LINESTRING") |>
  mutate(congestion = factor(congestion, levels = c("low", "moderate", "heavy", "severe")))
on_route <- st_intersection(route_area, buf); on_route$length_km <- as.numeric(st_length(on_route)) / 1000
on_route <- on_route |> filter(length_km > 0.05) |> arrange(congestion)
print(on_route |> st_drop_geometry() |> group_by(congestion, .drop = FALSE) |> summarise(km = sum(length_km)) |> mutate(share = km / sum(km)))
bbr <- st_bbox(st_buffer(st_transform(line, utm), 800) |> st_transform(4326))
r <- ggplot() +
  geom_sf(data = route_area, color = "gray80", linewidth = 0.2) +
  geom_sf(data = line, color = "black", linewidth = 3) +
  geom_sf(data = on_route, aes(color = congestion), linewidth = 1.6) +
  scale_color_manual(values = cols, drop = FALSE) +
  coord_sf(xlim = bbr[c("xmin", "xmax")], ylim = bbr[c("ymin", "ymax")]) +
  labs(color = "Congestion") + theme_void(base_size = 20)
ggsave(file.path(out, "route_traffic_map.png"), r, width = 9, height = 10, dpi = 150, bg = "white")

# 5. mapboxapi examples shown on slides
print(mb_matrix(origins = list(gap, coney), destinations = list(downtown), profile = "driving-traffic", access_token = token))
print(mb_directions(origin = coney, destination = downtown, profile = "driving-traffic",
                    depart_at = sprintf("%sT09:00", next_monday), access_token = token))
cat("SLIDE EXAMPLES DONE\n")
