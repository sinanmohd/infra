#!/bin/sh
set -e

input() {
	jq --raw-output --arg key "$1" \
		'.[$key] // error("\($key) is missing")' "$json"
}

main() {
	GH_REPO="$(input github)"
	export GH_REPO

	base="$(input base)"
	branch="$(input branch)"
	title="$(input title)"
	body="$(input body)"

	url="$(gh pr list --head="$branch" --state=open --json=url --jq='.[].url')"
	if [ -z "$url" ]; then
		url="$(gh pr create --base="$base" --head="$branch" \
			--title="$title" --body="$body")"
	fi
	printf '%s\n' "$url"

	if jq --exit-status .autoMerge "$json" >/dev/null; then
		gh pr merge --auto --merge -- "$url"
	fi
}

finish() {
	printf 'exit status: %s\n' "$?" >>"$log"
	cat "$log"
	mv --force --no-target-directory -- "$log" "$json.log"
}

if [ "$#" -ne 1 ] || [ ! -f "$1" ]; then
	printf 'usage: mkpr <input.json>\n' >&2
	exit 2
fi
json="$(realpath --no-symlinks -- "$1")"
rm --force -- "$json.log"
log="$(mktemp)"
trap finish EXIT

main >"$log" 2>&1
