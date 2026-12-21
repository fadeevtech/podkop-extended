#!/bin/sh
set -eu
cd "$(dirname "$0")"
d=/etc/podkop-xhttp
facade=/usr/lib/podkop/sing_box_config_facade.sh
init=/etc/init.d/podkop
mkdir -p "$d"
[ -s "$facade" ] && [ -x "$init" ]
if ! grep -q 'podkop-xhttp:' "$facade"; then
    cp -p "$facade" "$d/facade.orig"
fi
[ -s "$d/facade.orig" ]
if ! grep -qF '/etc/init.d/podkop-xhttp stop' "$init"; then
    cp -p "$init" "$d/init.orig"
    sed '/^stop_service() {/a\    /etc/init.d/podkop-xhttp stop >/dev/null 2>\&1 || true' "$init" >"$d/init.new"
    grep -qF '/etc/init.d/podkop-xhttp stop' "$d/init.new"
    sh -n "$d/init.new"
    chmod 755 "$d/init.new"
    mv "$d/init.new" "$init"
fi
cp podkop-xhttp.init /etc/init.d/podkop-xhttp
chmod 755 /etc/init.d/podkop-xhttp
echo '1.1.0' >"$d/version"
sh subscriptions/install.sh
/etc/init.d/cron restart
