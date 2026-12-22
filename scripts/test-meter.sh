#!/bin/zsh
# Run from any directory. Fixtures are synthetic and never overwrite saved maps.
set -eu
cd "${0:A:h}/.."
mkdir -p .build
swift=(swiftc -module-cache-path "$PWD/.build/modules" -swift-version 5)
"${swift[@]}" Bar.swift Tests/BarTests.swift -o .build/test-bars
.build/test-bars
"${swift[@]}" WaveZoom.swift Tests/WaveZoomTests.swift -o .build/test-zoom
.build/test-zoom
"${swift[@]}" Bar.swift Regroup.swift Reanalysis.swift Tests/RegroupTests.swift -o .build/test-regroup
"${swift[@]}" Bar.swift Regroup.swift Reanalysis.swift Model.swift Transcribe.swift MapEditing.swift WaveZoom.swift Tests/EditingTests.swift -o .build/test-edits
.build/test-edits
.venv/bin/python - <<'PY'
import subprocess
import sys
import tempfile
with tempfile.TemporaryDirectory() as folder:
    subprocess.run([".build/test-regroup", folder], check=True)
    subprocess.run([sys.executable, "Tests/test_exports.py", folder], check=True)
PY
"${swift[@]}" Bar.swift Transcribe.swift Tests/TranscribeTests.swift -o .build/test-transcribe
.build/test-transcribe
