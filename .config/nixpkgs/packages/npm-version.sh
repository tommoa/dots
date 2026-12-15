# Shared by package updaters that pin stable npm releases.
stable='\A[0-9]+\.[0-9]+\.[0-9]+\z'

latest_npm_version() {
    local latest code
    latest=$(npm view --json --fetch-retries=0 --fetch-timeout=10000 -- "$1@latest" version) || {
        # npm also fails on local errors such as an unreadable cache.
        [ "$?" -lt 126 ] || return 1
        code=$(printf '%s' "$latest" | jq -er '.error.code') || return 1
        case "$code" in
            ENOTFOUND|EAI_AGAIN|ECONN*|ENET*|EHOST*|ETIMEDOUT|ESOCKETTIMEDOUT|FETCH_ERROR|E408|E429|E5??)
                return 75 ;;
            *) return 1 ;;
        esac
    }

    # jq -e returns 4 for an unusable response. Other parser errors are fatal.
    printf '%s' "$latest" | jq -esr --raw-input --arg stable "$stable" \
        'fromjson? | strings | select(test($stable))' || {
        if [ "$?" -eq 4 ]; then
            printf 'npm did not return a single stable %s version\n' "$1" >&2
            return 75
        fi
        printf 'Could not parse the %s version with jq\n' "$1" >&2
        return 1
    }
}
