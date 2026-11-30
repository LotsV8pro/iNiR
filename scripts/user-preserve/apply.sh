#!/usr/bin/env bash
# Reapply local edits after inir update overwrites the payload.
# Apply per file: one stale hunk must not block the other edits.
set -uo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
patch="$repo/scripts/user-preserve/local.patch"
marker="$repo/scripts/user-preserve/.applied-$(git -C "$repo" rev-parse --short HEAD)"

[[ -f "$patch" ]] || exit 0
[[ -f "$marker" ]] && exit 0

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

csplit -s -z -f "$tmp/part-" -b '%03d.patch' "$patch" '/^diff --git /' '{*}' || exit 0

ok=0
skipped=0
for part in "$tmp"/part-*.patch; do
    [[ -s "$part" ]] || continue
    if git -C "$repo" apply --check "$part" >/dev/null 2>&1; then
        git -C "$repo" apply "$part" && ok=$((ok + 1))
    elif ! git -C "$repo" diff --quiet -- "$(grep -m1 '^diff --git' "$part" | awk '{print $3}' | sed 's|^a/||')"; then
        # Edits already present in the worktree. Nothing to do.
        :
    else
        skipped=$((skipped + 1))
        printf 'user-preserve: stale hunk in %s, needs a fresh patch\n' "$(grep -m1 '^diff --git' "$part" | awk '{print $3}')" >&2
    fi
done

if (( skipped == 0 )); then
    touch "$marker"
fi
printf 'user-preserve: applied %d, skipped %d\n' "$ok" "$skipped" >&2
