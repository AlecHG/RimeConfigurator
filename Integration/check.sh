set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/trial"
rsync -a --exclude='*.userdb' --exclude=build --exclude=sync --exclude=installation.yaml "$HOME/Library/Rime/" "$tmp/trial/"
swiftc -parse-as-library -I .build/release -Xcc -fmodule-map-file=.build/checkouts/Yams/Sources/CYaml/include/module.modulemap .build/release/{Yams,CYaml}.o Sources/{ContentView,Ice}.swift Sources/Models/*.swift Sources/Views/*.swift Integration/Smoke.swift -o "$tmp/smoke"
"$tmp/smoke" "$tmp/trial" --test
