#!/bin/sh
# Run only on a test image with the add-on installed. Use a private UCI directory.
set -eu
umask 077
export T=$(mktemp -d /tmp/podkop-regression.XXXXXX)
cd "$T"
mkdir config state bin delta
cp /etc/podkop-xhttp/*.uc /etc/podkop-xhttp/health.jq .
sed -e "s|/etc/config|$T/config|g;s|/etc/podkop-xhttp|$T|g;s|/tmp/podkop-subscriptions|$T/state|g;s|/etc/init.d/podkop|$T/bin/restart|g;s|/usr/libexec/rpcd/podkop.subscription|$T/bin/fetch|g;s|^PATH=|PATH=$T/bin:|" /etc/podkop-xhttp/schedule >schedule
sed -e "s|/etc/config|$T/config|g;s|/etc/podkop-xhttp|$T|g;s|/tmp/podkop-subscriptions|$T/state|g" /etc/podkop-xhttp/dashboard-control >dashboard-control
cat >bin/uci <<'EOF'
#!/bin/sh
exec /sbin/uci -c "$T/config" -P "$T/delta" "$@"
EOF
cat >bin/fetch <<'EOF'
#!/bin/sh
cat >/dev/null
jq -n --arg data "$(base64 -w 0 "$T/feed")" '{data:$data}'
EOF
cat >bin/restart <<'EOF'
#!/bin/sh
echo restart >>"$T/restarts"
if [ -f "$T/fail" ]; then exit 1; fi
if [ -f "$T/edit" ]; then echo " option edited '1'" >>"$T/config/podkop"; fi
EOF
cat >bin/podkop <<'EOF'
#!/bin/sh
case "$2" in
get_proxies) echo '{"proxies":{"main-out":{"type":"Selector","now":"main-1-out"}}}';;
get_proxy_latency)
    echo "$3" >>"$T/calls"
    if [ "$3" = main-1-out ] && [ -f "$T/broken" ]; then exit 1; fi
    if [ "$3" = main-2-out ] && [ -f "$T/second-down" ]; then exit 1; fi
    if [ -f "$T/offline" ]; then exit 1; fi
    if [ "$3" = main-1-out ]; then echo '{"delay":100}'; else echo '{"delay":90}'; fi;;
set_group_proxy) echo "$4" >"$T/switched"; echo '{"success":true}';;
esac
EOF
for f in nft pidof logger; do printf '#!/bin/sh\nexit 0\n' >bin/$f; done
chmod +x bin/* dashboard-control
cat >config/podkop <<'EOF'
config section 'main'
 option connection_type 'proxy'
 option proxy_config_type 'subscription'
 option sub_url 'https://test.invalid/'
 option sub_interval '1'
 option sub_fastest '1'
 option sub_all '1'
 option sub_ping '1,2'
 list selector_proxy_links 'trojan://demo@test.invalid:443#First'
 list selector_proxy_links 'trojan://demo@test.invalid:444#Second'
EOF
printf '%s\n' 'trojan://new@test.invalid:443#First' 'trojan://demo@test.invalid:444#Second' >feed
printf '%s' 'trojan://demo@test.invalid:443' | sha256sum | cut -d' ' -f1 >dashboard-pin
request(){ touch state/dashboard-request; sh schedule; cat state/dashboard-refresh; }
cp config/podkop original
touch offline
request
grep -qx offline state/dashboard-refresh
cmp original config/podkop
echo PASS-offline-rollback
touch edit
request || true
grep -qx conflict state/dashboard-refresh
grep -q edited config/podkop
echo PASS-concurrent-edit
cp original config/podkop
rm edit offline
request
grep -qx updated state/dashboard-refresh
grep -q 'trojan://new' config/podkop
[ "$(PATH="$T/bin:$PATH" ./dashboard-control pinned)" = 1 ]
echo PASS-rotation
rm dashboard-pin
echo 0 >state/ping
sh schedule
test ! -f switched
echo " option sub_margin '5'" >>config/podkop
sh schedule
grep -qx main-2-out switched
echo PASS-hysteresis
echo " option service_restart 'weekly'" >>config/podkop
echo " option service_restart_day '$(date +%w)'" >>config/podkop
echo " option service_restart_time '$(date -d "@$(($(date +%s)-120))" +%H:%M)'" >>config/podkop
touch fail
sh schedule
test ! -f state/service-restart-date
rm fail
sh schedule
test -s state/service-restart-date
n=$(wc -l <restarts)
sh schedule
test "$n" = "$(wc -l <restarts)"
echo PASS-restart-retry-once
for input in plain b64; do
    if [ "$input" = plain ]; then cat feed; else base64 feed; fi | ucode merge.uc --preview | jq -e '(.links|length)==2'
done
echo PASS-preview

cp original config/podkop
echo " option sub_keep '3'" >>config/podkop
echo " list selector_proxy_links 'trojan://manual@test.invalid:445#First'" >>config/podkop
request
grep -qx updated state/dashboard-refresh
grep -q "sub_ping '1,2'" config/podkop
grep -q "sub_keep '3'" config/podkop
grep -q 'trojan://new' config/podkop
echo PASS-manual-name-collision

# Policy changes must not override an existing unchecked row.
cp original config/podkop
sed -i "s/sub_ping '1,2'/sub_ping '1'/" config/podkop
echo " option sub_new 'skip'" >>config/podkop
echo 'trojan://demo@test.invalid:446#Unknown' >>feed
request
! grep -q Unknown config/podkop || exit 1
sed -i "s/sub_new 'skip'/sub_new 'add'/" config/podkop
request
grep -q Unknown config/podkop
grep -q "sub_ping '1'" config/podkop
sed -i "s/sub_new 'add'/sub_new 'ping'/" config/podkop
echo 'trojan://demo@test.invalid:447#Another' >>feed
request
grep -q "sub_ping '1,4'" config/podkop
echo PASS-new-server-policies

cp original config/podkop
sed -i "s/sub_fastest '1'/sub_fastest '0'/" config/podkop
echo " option sub_failover '1'" >>config/podkop
rm -f switched state/health.json
>calls
touch broken
sh schedule quick
sh schedule quick
test ! -f switched
test "$(wc -l <calls)" -eq 2
sh schedule quick
grep -qx main-2-out switched
test "$(wc -l <calls)" -eq 4
echo PASS-emergency-after-three
rm switched
touch offline
for n in 1 2 3; do sh schedule quick; done
test ! -f switched
rm broken offline
for n in $(seq 1 10); do sh schedule quick; done
jq -e '.failures==0 and (.rows[0].history|length)==10 and .rows[0].availability==100' state/health.json
printf '%s' 'trojan://demo@test.invalid:443' | sha256sum | cut -d' ' -f1 >dashboard-pin
touch broken
for n in 1 2 3; do sh schedule quick; done
test ! -f switched
rm broken dashboard-pin
echo PASS-bounded-history-pin-all-offline

cp original config/podkop
echo " option sub_rank 'stable'" >>config/podkop
echo " option sub_margin '0'" >>config/podkop
rm -f state/health.json
touch second-down
sh schedule
rm second-down
echo 0 >state/ping
sh schedule
test ! -f switched
jq -e '.rows[1].availability==50 and .rows[1].score>.rows[0].score and .rows[1].ms<.rows[0].ms' state/health.json
sed -i "s/sub_rank 'stable'/sub_rank 'fast'/" config/podkop
sh schedule
grep -qx main-2-out switched
rm switched
echo 0 >state/ping
sh schedule
test ! -f switched
echo PASS-stable-ranking-fast-cooldown
echo 1.1.0 >version
PATH="$T/bin:$PATH" ./dashboard-control status | jq -e '.version=="1.1.0" and (.results[0].history|length)>0 and (.results[0]|has("key")|not)'
echo PASS-dashboard
