#!/bin/sh
set -eu
umask 077
bundle=$(mktemp -d /tmp/podkop-install.XXXXXX)
trap 'find "$bundle" -type f -exec rm -f {} \;; rmdir "$bundle/subscriptions" "$bundle" 2>/dev/null || true' EXIT
if command -v base64 >/dev/null; then
    sed '1,/^__PODKOP_ARCHIVE__$/d' "$0" | base64 -d >"$bundle/archive.tar.gz"
else
sed '1,/^__PODKOP_ARCHIVE__$/d' "$0" | LC_ALL=C awk '
    BEGIN { alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/" }
    {
        for (i=1; i<=length($0); i++) {
            ch=substr($0,i,1)
            if (ch=="=") exit
            n=index(alphabet,ch)-1
            if (n<0) exit 1
            value=value*64+n
            bits+=6
            if (bits>=8) {
                bits-=8
                divisor=2^bits
                byte=int(value/divisor)
                printf "%c", byte
                value-=byte*divisor
            }
        }
    }
' >"$bundle/archive.tar.gz"
fi
tar -xzf "$bundle/archive.tar.gz" -C "$bundle"
rm -f "$bundle/archive.tar.gz"
sh "$bundle/install-router.sh" "$@"
exit
__PODKOP_ARCHIVE__
