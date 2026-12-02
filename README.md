# Analyzing Mobility with Mapbox Data

Materials for the hands-on training **"Analyzing Mobility Using Mapbox Data"** (December 3, 2026), part of the *Measuring and Analysing Mobility* sessions by the World Bank's ieConnect for Impact program.

The training shows how to collect and analyze two types of mobility data from [Mapbox](https://www.mapbox.com/):

1. **Origin–destination (O-D) travel times** ([Directions API](https://docs.mapbox.com/api/navigation/directions/)): travel time, distance and route between locations, under live traffic or for a future departure time.
2. **Traffic levels** ([Mapbox Traffic tileset](https://docs.mapbox.com/data/tilesets/reference/mapbox-traffic-v1/)): live congestion levels for every road segment in an area.

It also shows how to combine the two. The example city is **Nairobi, Kenya**. (The presentation slides use Brooklyn, New York.)

## Tutorials

Both tutorials do the same steps — pick your language:

| Language | Tutorial |
|---|---|
| R | [R/mapbox_tutorial_r.md](R/mapbox_tutorial_r.md) |
| Python | [python/mapbox_tutorial_python.md](python/mapbox_tutorial_python.md) |

Each tutorial covers:

1. About Mapbox (data, costs)
2. Setup: getting and storing a token, loading packages
3. O-D travel times: live traffic, different O-D pairs, different departure times, computing speeds
4. Traffic levels: extracting congestion for a city boundary, mapping, and example analyses
5. Combining O-D travel times and traffic levels
6. **Exercise**: apply everything to a city of your choice

The code is shown in full so you can copy and paste it into RStudio, Jupyter, VS Code, or any other editor.

## Requirements

- A **Mapbox access token** (free account at [account.mapbox.com](https://account.mapbox.com/); the free tier covers everything in this training).
- **R**: `httr2`, `dplyr`, `purrr`, `tidyr`, `ggplot2`, `sf`, `mapboxapi`, `geodata`
- **Python**: `requests`, `pandas`, `geopandas`, `shapely`, `matplotlib`, `mercantile`, `mapbox-vector-tile`

Familiarity with R or Python is assumed.

## Repository structure

```
R/
  mapbox_tutorial_r.Rmd        # R tutorial source
  mapbox_tutorial_r.md         # R tutorial with outputs (read this on GitHub)
  figures/
python/
  mapbox_tutorial_python.src.md  # Python tutorial source
  mapbox_tutorial_python.md      # Python tutorial with outputs (read this on GitHub)
  figures/
_build/                          # scripts that run the tutorials and render outputs
```

To re-run both tutorials and regenerate the outputs (requires `MAPBOX_TOKEN` in `~/.Renviron`): `bash _build/build.sh`.

## Keep your token private

Never commit your token to GitHub. Store it in `.Renviron` (R) or an environment variable (Python), as shown in the tutorials.
