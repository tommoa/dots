#!/bin/sh

set -eu
umask 077

export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
boost_command="$HOME/.local/bin/quick-boost"
ow_session="$XDG_STATE_HOME/ow/auth.json"
[ -x "$boost_command" ] && [ -x "$HOME/.local/bin/ow" ] && [ -s "$ow_session" ] || exit 0

cache_dir="${AIKEYS_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/aikeys-tmux-status}"
cache_file="$cache_dir/boost"
lock_dir="$cache_dir/boost.lock"
cache_ttl=60

cache_is_fresh() {
	[ -f "$cache_file" ] || return 1
	mtime=$(stat -c %Y "$cache_file") || return 1
	now=$(date +%s)
	[ "$now" -lt "$((mtime + cache_ttl))" ]
}

if ! cache_is_fresh; then
	mkdir -p "$cache_dir"
	if mkdir "$lock_dir" 2>/dev/null; then
		trap 'rmdir "$lock_dir"' EXIT
		if ! cache_is_fresh; then
			result=$(timeout --kill-after=1s 5s "$boost_command" --status </dev/null 2>/dev/null) || result=
			case "$result" in
				'Quick Boost available ('*').') status=ready ;;
				*) status= ;;
			esac
			printf '%s\n' "$status" > "$cache_file.$$"
			mv "$cache_file.$$" "$cache_file"
		fi
	fi
fi

if status=$(cat "$cache_file" 2>/dev/null) && [ "$status" = ready ]; then
	printf '⚡'
fi
