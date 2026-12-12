#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p resultados/diagnostico_modelo
python tests/audit.py | tee resultados/audit.log
python tests/review_rc.py | tee resultados/review.log
python tests/make_video_diagnostics.py | tee resultados/patterns.log
python tests/check_driver_video.py | tee resultados/driver.log
python tests/geometry_oracle.py | tee resultados/geometry.log
exe=$(mktemp); trap 'rm -f "$exe"' EXIT
${CXX:-g++} -std=c++17 -O2 -Wall -Wextra tests/video_rc_model.cpp -o "$exe"
"$exe" | tee resultados/video_model.log
python - <<'PY'
from pathlib import Path
from PIL import Image
for f in Path('resultados/diagnostico_modelo').glob('*.ppm'):
    Image.open(f).save(f.with_suffix('.png'));f.unlink()
PY
