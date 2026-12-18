#!/usr/bin/env bash
# PreToolUse hook for Edit/Write/NotebookEdit: block edits to top-level folders
# this repo does not track (third-party addons, Blizzard UI). The allowed names
# are the "!/name" lines in .gitignore, so a new tracked folder needs no change here.
# Paths outside the project (scratchpad, memory) are allowed.

norm() {
	local p=${1//\\//}
	if [[ $p =~ ^([A-Za-z]):/(.*)$ ]]; then p="/${BASH_REMATCH[1]}/${BASH_REMATCH[2]}"; fi
	printf "%s" "$p"
}

path=$(sed -n 's/.*"\(file_path\|notebook_path\)"[[:space:]]*:[[:space:]]*"\(\([^"\\]\|\\.\)*\)".*/\2/p' | head -n 1)
path=${path//\\\\/\\}
[[ -z $path ]] && exit 0

root=$(norm "${CLAUDE_PROJECT_DIR:-$PWD}")
path=$(norm "$path")
[[ $path == /* ]] || path="$root/$path"
[[ ${path,,} == "${root,,}"/* ]] || exit 0

top=${path:${#root}+1}
top=${top%%/*}
while IFS= read -r name; do
	[[ ${name,,} == "${top,,}" ]] && exit 0
done < <(sed -n 's#^!/\([^/]*\).*#\1#p' "${CLAUDE_PROJECT_DIR:-$PWD}/.gitignore" | tr -d '\r')

echo "Blocked: '$top' is not tracked by this repo (third-party addon or Blizzard UI). Read it, but do not edit it. If it is a new Pandia path, add a '!/$top' line to .gitignore first." >&2
exit 2
