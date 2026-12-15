#!/bin/sh

set -eu

package_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
. "$package_dir/../npm-version.sh"
metadata="$package_dir/metadata.json"

if ! name=$(jq -esr 'select(length == 1) | .[0].name | strings | select(length > 0)' "$metadata") || \
    ! current=$(jq -esr --arg stable "$stable" 'select(length == 1) | .[0].version | strings | select(test($stable))' "$metadata"); then
    printf 'Could not read a stable Cursor plugin version from %s\n' "$metadata" >&2
    exit 1
fi

trap 'exit 1' HUP INT TERM
version=$(latest_npm_version "$name")
if [ "$current" = "$version" ]; then
    printf '%s is already at %s\n' "$name" "$version"
    exit 0
fi

temp=$(mktemp "$metadata.tmp.XXXXXX") || exit 1
trap 'rm -f "$temp"; exit 1' EXIT
cp -p "$metadata" "$temp"
jq --arg version "$version" '.version = $version' "$metadata" > "$temp"
mv "$temp" "$metadata"
trap - EXIT
printf 'Updated %s from %s to %s\n' "$name" "$current" "$version"
