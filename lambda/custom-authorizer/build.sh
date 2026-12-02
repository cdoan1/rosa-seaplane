#!/usr/bin/env bash
# Build the custom-authorizer Lambda deployment package (zip) for the
# provided.al2023 runtime. Output: lambda/custom-authorizer/dist/custom-authorizer.zip
set -euo pipefail

cd "$(dirname "$0")"

rm -rf dist
mkdir -p dist
CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -trimpath -ldflags="-s -w" -o dist/bootstrap .
(cd dist && zip -q custom-authorizer.zip bootstrap)
echo "built dist/custom-authorizer.zip"
