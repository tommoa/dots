#!/bin/sh

set -eu

package_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
metadata="$package_dir/metadata.json"
stable='\A[0-9]+\.[0-9]+\.[0-9]+\z'

if ! name=$(jq -esr 'select(length == 1) | .[0].name | strings | select(length > 0)' "$metadata") || \
    ! current=$(jq -esr --arg stable "$stable" 'select(length == 1) | .[0].version | strings | select(test($stable))' "$metadata"); then
    printf 'Could not read a stable Cursor plugin version from %s\n' "$metadata" >&2
    exit 1
fi

trap 'exit 1' HUP INT TERM
# Exit 75 only for lookup failures; update-nix can keep the pin on an automatic refresh.
latest=$(npm view --json --fetch-retries=0 --fetch-timeout=10000 -- "$name@latest" version) || {
    status=$?
    if [ "$status" -gt 128 ]; then
        exit "$status"
    fi
    printf 'Could not look up the latest %s version\n' "$name" >&2
    exit 75
}
# Invalid registry data yields no result (jq -e status 4). Parser failures
# and interrupts must not be mistaken for a failed remote lookup.
version=$(printf '%s' "$latest" | jq -esr --raw-input --arg stable "$stable" 'fromjson? | strings | select(test($stable))') || {
    status=$?
    if [ "$status" -eq 4 ]; then
        printf 'npm did not return a single stable %s version\n' "$name" >&2
        exit 75
    fi
    printf 'Could not parse the %s version with jq\n' "$name" >&2
    exit 1
}
if [ "$current" = "$version" ]; then
    printf '%s is already at %s\n' "$name" "$version"
    exit 0
fi

temp=$(mktemp "$metadata.tmp.XXXXXX")
trap 'rm -f "$temp"' EXIT
cp -p "$metadata" "$temp"
jq --arg version "$version" '.version = $version' "$metadata" > "$temp"
mv "$temp" "$metadata"
printf 'Updated %s from %s to %s\n' "$name" "$current" "$version"
