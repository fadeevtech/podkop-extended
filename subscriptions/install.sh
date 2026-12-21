#!/bin/sh
set -eu
cd "$(dirname "$0")"
d=/etc/podkop-xhttp
lib=/usr/lib/podkop/sing_box_config_facade.sh
web=/www/luci-static/resources/view/podkop
test -f "$d/facade.orig"
test -f "$web/section.js"
mkdir -p "$d/subscriptions-backup"
for path in "$web/section.js" "$lib" "$d/convert.uc" "$d/prepare" "$d/hook"; do
    target="$d/subscriptions-backup/${path##*/}"
    if [ -f "$path" ] && [ ! -f "$target" ]; then cp -p "$path" "$target"; fi
done
sh -n podkop.subscription
sh -n prepare
ucode convert.uc >/dev/null
cp convert.uc prepare hook run-xray "$d/"
chmod 644 "$d/convert.uc" "$d/hook"
chmod 700 "$d/prepare"
chmod 755 "$d/run-xray"
sed '/^sing_box_cf_add_proxy_outbound() {/,/^}/ { /local udp_over_tcp=/r /etc/podkop-xhttp/hook
}' "$d/facade.orig" > "$lib.new"
grep -q 'podkop-xhttp:' "$lib.new"
sh -n "$lib.new"
chmod 755 "$lib.new"
mv "$lib.new" "$lib"
mkdir -p /usr/libexec/rpcd
cp podkop.subscription /usr/libexec/rpcd/
chmod 755 /usr/libexec/rpcd/podkop.subscription
echo '{"luci-app-podkop":{"description":"Import Podkop subscription","write":{"ubus":{"podkop.subscription":["fetch","preview"]}}}}' > /usr/share/rpcd/acl.d/podkop-subscriptions.json
sh install-auto.sh
sh install-ui.sh
/etc/init.d/rpcd restart
sleep 2
ubus -v list podkop.subscription
