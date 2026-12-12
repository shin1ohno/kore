#!/usr/bin/env bash
# Sync the repo to a Mac over ssh and run `swift build` + `swift test` there.
# Usage: scripts/remote-build.sh <host>
set -u
host="${1:?usage: remote-build.sh <host>}"
root="$(cd "$(dirname "$0")/.." && pwd)"
remote_dir="ManagedProjects/kore"

ssh -o BatchMode=yes "$host" "mkdir -p $remote_dir" || { echo "STATUS[$host]: ssh failed"; exit 1; }
rsync -a --delete --exclude .build --exclude .git --exclude dist "$root/" "$host:$remote_dir/" \
  || { echo "STATUS[$host]: rsync failed"; exit 1; }

ssh -o BatchMode=yes "$host" "cd $remote_dir && swift build 2>&1; echo BUILD_EXIT=\$? ; swift test 2>&1; echo TEST_EXIT=\$?" | tee /dev/stderr \
  | grep -E '^(BUILD_EXIT|TEST_EXIT)=' > "${TMPDIR:-/tmp}/kore-remote-build.$$"
build=$(grep BUILD_EXIT "${TMPDIR:-/tmp}/kore-remote-build.$$" | cut -d= -f2)
test_=$(grep TEST_EXIT "${TMPDIR:-/tmp}/kore-remote-build.$$" | cut -d= -f2)
rm -f "${TMPDIR:-/tmp}/kore-remote-build.$$"
echo "STATUS[$host]: swift build exit=${build:-?} swift test exit=${test_:-?}"
[ "${build:-1}" = 0 ] && [ "${test_:-1}" = 0 ]
