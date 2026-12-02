#!/bin/bash
# Runs both tutorials end-to-end and writes the rendered markdown (with outputs and figures).
# Usage (from anywhere):  bash _build/build.sh
# Requires MAPBOX_TOKEN in ~/.Renviron (the token is masked in all outputs).
cd "$(dirname "$0")/.."
export MAPBOX_TOKEN="$(Rscript -e 'cat(Sys.getenv("MAPBOX_TOKEN"))')"
LOG=_build/build_log.txt
R_PKGS='c("httr2","dplyr","purrr","tidyr","ggplot2","sf","mapboxapi","geodata","knitr","scales")'
VENV="$HOME/.venvs/mapbox-training"
{
  echo "== Token found: $([ -n "$MAPBOX_TOKEN" ] && echo yes || echo NO)"
  echo "== R packages"
  Rscript -e "pk <- $R_PKGS; miss <- pk[!pk %in% rownames(installed.packages())]; if (length(miss)) install.packages(miss, repos = 'https://cloud.r-project.org'); cat(R.version.string, '\n'); for (p in pk) cat(p, as.character(packageVersion(p)), '\n')"
  echo "== Knit R tutorial"
  (cd R && Rscript -e 'knitr::knit("mapbox_tutorial_r.Rmd", output = "mapbox_tutorial_r.md", quiet = TRUE)')
  echo "== Python environment"
  [ -d "$VENV" ] || python3 -m venv "$VENV"
  "$VENV/bin/pip" install -q --upgrade pip
  "$VENV/bin/pip" install -q requests pandas geopandas shapely matplotlib mercantile mapbox-vector-tile
  "$VENV/bin/python" --version
  "$VENV/bin/pip" list 2>/dev/null | grep -iE "^(requests|pandas|geopandas|shapely|matplotlib|mercantile|mapbox.vector.tile|pyogrio) "
  echo "== Run Python tutorial"
  "$VENV/bin/python" _build/execute_md.py python/mapbox_tutorial_python.src.md python/mapbox_tutorial_python.md
  if [ -z "$SKIP_SLIDES" ]; then
    echo "== Slide examples"
    Rscript _build/slide_examples.R
  fi
} > "$LOG" 2>&1
# Never leave the token in any output
if [ -n "$MAPBOX_TOKEN" ]; then
  for f in "$LOG" R/mapbox_tutorial_r.md python/mapbox_tutorial_python.md _build/slide_figures/*.json; do
    [ -f "$f" ] && perl -pi -e "s/\Q$MAPBOX_TOKEN\E/YOUR_TOKEN/g" "$f"
  done
fi
echo "Finished. Log: $LOG"
