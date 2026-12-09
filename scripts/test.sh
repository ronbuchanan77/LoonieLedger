#!/usr/bin/env bash
# Runs `swift test` in every Swift package under Packages/.
# Usage: scripts/test.sh [extra swift test arguments, e.g. --filter Smoke]
set -euo pipefail
cd "$(dirname "$0")/.."

failed=()
for package in Packages/*/; do
    package="${package%/}"
    [ -f "$package/Package.swift" ] || continue
    # A package with no test target has nothing to run.
    if [ ! -d "$package/Tests" ]; then
        echo "==> $package: no tests (building only)"
        swift build --package-path "$package" || failed+=("$package")
        continue
    fi
    echo "==> $package"
    swift test --package-path "$package" "$@" || failed+=("$package")
done

if [ ${#failed[@]} -gt 0 ]; then
    echo "FAILED: ${failed[*]}"
    exit 1
fi
echo "All packages passed."
