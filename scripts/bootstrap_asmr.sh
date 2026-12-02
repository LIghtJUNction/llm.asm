#!/usr/bin/env bash
# Build the pinned ASMR release with manifest build-script support.
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
source_dir="$root/.asmr/toolchain"
revision=4ba11dc95eda19e5d5ef0fed849850e9ab9acd68
patch="$root/scripts/asmr-build-script.patch"

if [[ ! -d "$source_dir/.git" ]]; then
    git init -q "$source_dir"
fi
if ! git -C "$source_dir" cat-file -e "$revision^{commit}" 2>/dev/null; then
    git -C "$source_dir" fetch -q --depth=1 https://github.com/asmrsh/asmr.git "$revision"
fi
git -C "$source_dir" checkout -q --detach "$revision"
if git -C "$source_dir" apply --unidiff-zero --check "$patch"; then
    git -C "$source_dir" apply --unidiff-zero "$patch"
elif ! git -C "$source_dir" apply --unidiff-zero --reverse --check "$patch"; then
    echo "Cannot apply ASMR build-script support to $source_dir" >&2
    exit 1
fi
(cd "$source_dir" && ./scripts/bootstrap.sh)
