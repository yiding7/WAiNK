#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build="$(mktemp -d -t waink-tests)"
trap 'rm -rf "$build"' EXIT
shasum -a 256 -c Tests/model.sha256
xcrun coremlcompiler compile App/Model/car_classifier.mlpackage "$build"
xcrun coremlcompiler compile App/Model/yolo11n.mlpackage "$build"
xcrun coremlcompiler compile App/Model/landmark_encoder.mlpackage "$build"
cp App/Resources/*.json App/Resources/landmark-vectors.bin "$build/"
cp -R App/Resources/*.lproj "$build/"
xcrun swiftc -module-cache-path "$build/modules" App/Recognition/*.swift App/Camera/ViewfinderGeometry.swift App/Interface/ScanPress.swift App/Interface/ScanNotice.swift App/Interface/ScanHistory.swift App/Interface/Scanner.swift Tests/ScanFlow.swift Tests/EvaluateLandmarks.swift Tests/main.swift -o "$build/check"
"$build/check" "$build/car_classifier.mlmodelc"
