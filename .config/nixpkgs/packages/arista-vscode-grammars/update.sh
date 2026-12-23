#!/usr/bin/env bash

set -euo pipefail

gitiles_url="https://gerrit.corp.arista.io/plugins/gitiles/tools/arista-vscode"
requested_rev=""
check_only=0

usage() {
    cat <<'EOF'
Usage: bash packages/arista-vscode-grammars/update.sh [--check] [--rev COMMIT]

Refresh the pinned tools/arista-vscode revision and source hash used for
work-only T3 Code syntax highlighting (TAC and AReX).

Options:
  --check       Compare the selected Gerrit revision with the pin without
                fetching source or updating metadata.json
  --rev COMMIT  Select a specific full Gerrit commit
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --check)
            check_only=1
            shift
            ;;
        --rev)
            [ "$#" -ge 2 ] || {
                printf '%s\n' '--rev requires a commit' >&2
                exit 2
            }
            requested_rev="$2"
            shift 2
            ;;
        -h | --help)
            usage
            exit 0
            ;;
        *)
            printf 'Unknown argument: %s\n' "$1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

package_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
metadata_file="$package_dir/metadata.json"
current_rev="$(jq -r '.rev // empty' "$metadata_file")"
current_version="$(jq -r '.upstreamVersion // empty' "$metadata_file")"

if [ -n "$requested_rev" ]; then
    rev="$requested_rev"
else
    # Gitiles prepends an XSSI guard line (`)]}'`) before JSON responses.
    rev="$(curl -fsSL "$gitiles_url/+/HEAD?format=JSON" | tail -n +2 | jq -r '.commit // empty')"
fi

if [[ ! "$rev" =~ ^[0-9a-f]{40}$ ]]; then
    printf 'Could not resolve a full Gerrit commit: %s\n' "$rev" >&2
    exit 1
fi

if [ "$check_only" -eq 1 ]; then
    if [ "$rev" = "$current_rev" ]; then
        printf 'arista-vscode-grammars %s is current at %s.\n' "$current_version" "$current_rev"
    else
        printf 'The selected tools/arista-vscode revision differs from the pin.\n'
        printf 'Current: %s (%s)\n' "$current_version" "$current_rev"
        printf 'Latest:  %s\n' "$rev"
    fi
    exit 0
fi

archive_url="$gitiles_url/+archive/$rev.tar.gz"
prefetch_json="$(nix store prefetch-file --json --unpack "$archive_url")"
source_hash="$(printf '%s' "$prefetch_json" | jq -r .hash)"
source_path="$(printf '%s' "$prefetch_json" | jq -r .storePath)"

for grammar in tac.tmLanguage.json arex.tmLanguage.json; do
    if [ ! -f "$source_path/syntaxes/$grammar" ]; then
        printf 'Expected grammar missing from fetched archive: syntaxes/%s\n' "$grammar" >&2
        exit 1
    fi
    jq empty "$source_path/syntaxes/$grammar"
done

upstream_version="$(jq -r '.version // empty' "$source_path/package.json")"
if [ -z "$upstream_version" ]; then
    printf '%s\n' 'Could not read the upstream version from package.json.' >&2
    exit 1
fi

tmp_file="$(mktemp)"
trap 'rm -f "$tmp_file"' EXIT INT TERM HUP

jq -n \
    --arg rev "$rev" \
    --arg sourceHash "$source_hash" \
    --arg upstreamVersion "$upstream_version" \
    '{
      rev: $rev,
      sourceHash: $sourceHash,
      upstreamVersion: $upstreamVersion
    }' > "$tmp_file"

mv "$tmp_file" "$metadata_file"
printf 'Updated arista-vscode-grammars to %s (%s).\n' "$upstream_version" "$rev"
