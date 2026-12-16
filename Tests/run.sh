#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
src="$PWD"
lib="${YEDU_BUILD_APP:-$src/../叶读.app}/Contents/Frameworks"
lib=$(cd "$lib" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/tests"
ln -s "$src/Tests/fixtures" "$tmp/fixtures"
for test in ${@:-Tests/*.swift}; do
    sed 's/let prefs = UserDefaults.standard/let prefs = UserDefaults(suiteName:CommandLine.arguments[1])!/; /^app.run()/d' main.swift > "$tmp/main.swift"
    cat "$test" >> "$tmp/main.swift"
    files=()
    for f in *.swift; do if [[ $f != main.swift ]]; then files+=("$f"); fi; done
    swiftc "$tmp/main.swift" "${files[@]}" -import-objc-header Books.h -larchive -L "$lib" -lmobi -Xlinker -rpath -Xlinker "$lib" -I "$(xcrun --show-sdk-path)/usr/include/libxml2" -o "$tmp/check"
    (cd "$tmp"; suite="YeduTest.$(uuidgen)"; ./check "$suite"; ./check "$suite" restart)
done
