#!/usr/bin/env bash

# Packs the lab for a machine that has neither the repository nor Dart: the
# committed code at HEAD (or --worktree for the files as they are) and the world
# the seed reads. The package goes to standard output.
#
#   package.sh [--worktree] > testlab.tgz

set -euo pipefail

root="$(git -C "$(dirname -- "$0")" rev-parse --show-toplevel)"
cd "$root"
paths=(docker-compose.testlab.yml test/e2e test/fixtures/truenas test/fixtures/unraid)

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
dart run tool/testlab/export_world.dart --output "$work/world.json" >&2

if [[ "${1:-}" == --worktree ]]; then
  # The tracked files and the new ones git does not ignore, as they are now.
  git ls-files -z --cached --others --exclude-standard -- "${paths[@]}" |
    while IFS= read -r -d '' file; do [[ -f "$file" ]] && printf '%s\0' "$file"; done >"$work/files"
  tar --no-xattrs --no-mac-metadata -cf "$work/lab.tar" --null -T "$work/files"
  tar --no-xattrs --no-mac-metadata -rf "$work/lab.tar" -C "$work" world.json
else
  git archive --format=tar --add-file="$work/world.json" -o "$work/lab.tar" HEAD "${paths[@]}"
fi
gzip -c "$work/lab.tar"
