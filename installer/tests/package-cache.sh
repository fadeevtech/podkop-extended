#!/bin/sh
set -eu
umask 077
root=$(mktemp -d /tmp/migration-cache-test.XXXXXX)
trap 'rm -rf "$root"' EXIT
sed -n '/^fetch() {/,/^# OpenWrt IPK/p' "$1" | sed '$d' >"$root/fetch.sh"
fail() { echo "$*" >&2; exit 1; }
. "$root/fetch.sh"
cd "$root"
mkdir cache stage
work="$root/stage"
export PODKOP_PACKAGE_DIR="$root/cache"
printf 'cache-test\n' >cache/trusted
hash=$(sha256sum cache/trusted | cut -d' ' -f1)
for name in trusted writable symbolic bad; do
    printf '%s %s https://test.invalid/unused\n' "$hash" "$name" >>assets.txt
done
cp cache/trusted cache/writable
chmod 666 cache/writable
ln -s trusted cache/symbolic
printf 'wrong\n' >cache/bad
inode() { ls -i "$1" | awk '{print $1}'; }
fetch trusted
test "$(inode cache/trusted)" = "$(inode stage/trusted)"
echo 'PASS trusted cache reused without duplicate data'
fetch writable
test "$(inode cache/writable)" != "$(inode stage/writable)"
echo 'PASS writable cache copied privately'
fetch symbolic
test ! -L stage/symbolic
test "$(inode cache/trusted)" != "$(inode stage/symbolic)"
echo 'PASS symbolic cache copied privately'
if (fetch bad); then fail 'corrupt cache accepted'; fi
echo 'PASS corrupt cache rejected'
