#!/bin/sh
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")"
fail() { printf 'Ошибка: %s\n' "$*" >&2; exit 1; }
say() { printf '%s\n' "$*"; }
mode=${1:-install}
case "$mode" in install|--check) ;; *) fail "Используйте без аргументов или с --check";; esac
[ "$(id -u)" = 0 ] || fail "Запустите от root"
[ -r /etc/openwrt_release ] || fail "Требуется OpenWrt"
. /etc/openwrt_release
[ "${DISTRIB_ID:-}" = OpenWrt ] || fail "Поддерживается официальная OpenWrt"
case "${DISTRIB_RELEASE:-}" in
    25.12.*) pm=apk; ext=apk ;;
    24.10.*) pm=opkg; ext=ipk ;;
    *) fail "Для этой сборки нужны OpenWrt 24.10.x или 25.12.x. Обнаружена ${DISTRIB_RELEASE:-неизвестная версия}" ;;
esac
command -v "$pm" >/dev/null || fail "Менеджер $pm отсутствует"
arch="${DISTRIB_ARCH:-}"
xray_zip=
if [ "$pm" = opkg ]; then
    case "$arch" in
        x86_64) xray_zip=Xray-linux-64.zip ;;
        i386_*) xray_zip=Xray-linux-32.zip ;;
        aarch64_*) xray_zip=Xray-linux-arm64-v8a.zip ;;
        arm_cortex-a[5789]*|arm_cortex-a1[567]*) xray_zip=Xray-linux-arm32-v7a.zip ;;
        *) fail "Для OpenWrt 24.10 эта сборка поддерживает x86, ARMv7 Cortex-A и ARM64" ;;
    esac
fi
engine="podkop-engine_1.14.10-r34_openwrt_$arch.$ext"
grep -qF " $engine " assets.txt || fail "Нет пакета движка для архитектуры $arch"
if [ "$pm" = apk ]; then
    installed() { apk list --installed "$1" 2>/dev/null | awk -v p="$1-" 'index($1,p)==1 && substr($1,length(p)+1,1)~/[0-9]/{print substr($1,length(p)+1);exit}'; }
    upstream='podkop-0.7.24-r1.apk'
    luci='luci-app-podkop-0.7.24-r1.apk'
else
    installed() { opkg status "$1" | awk '/^Version:/{print $2; exit}'; }
    upstream='podkop-v0.7.24-r1-all.ipk'
    luci='luci-app-podkop-v0.7.24-r1-all.ipk'
fi
i18n="luci-i18n-podkop-ru-0.7.24.$ext"
podkop_version=$(installed podkop)
luci_version=$(installed luci-app-podkop)
engine_version=$(installed podkop-engine)
check_version() {
    case "${1#v}" in
        ''|0.7.24|0.7.24-r1) ;;
        0.7.*)
            patch=${1#v0.7.}; patch=${patch#0.7.}; patch=${patch%%-*}
            case "$patch" in ''|*[!0-9]*) fail "Неизвестная версия $2: $1";; esac
            [ "$patch" -lt 24 ] || fail "Версия $2 $1 новее проверенной. Автоматическое понижение отключено" ;;
        *) fail "Автоматическая миграция $2 $1 не поддерживается" ;;
    esac
}
check_version "$podkop_version" Podkop
check_version "$luci_version" LuCI
[ -z "$engine_version" ] || [ "$engine_version" = 1.14.10-r34 ] ||
    fail "Уже установлен podkop-engine $engine_version. Для него этот установщик не проверен"
[ -z "$(installed podkop-engine-full)" ] || fail "Установлен podkop-engine-full. Нужна отдельная миграция"
if [ -z "$podkop_version" ] && [ -f /etc/config/podkop ]; then
    fail "Осталась конфигурация Podkop без установленного пакета. Сначала проверьте её версию"
fi
if [ -n "$(uci changes podkop 2>/dev/null)" ]; then fail "Есть несохранённые изменения Podkop"; fi
available=$(df -Pk /overlay 2>/dev/null | awk 'END{print $4}')
[ -n "$available" ] || available=$(df -Pk / | awk 'END{print $4}')
minimum=81920
if { [ -n "$(installed xray-core)" ] || [ -x /usr/libexec/podkop-xray ]; } && [ -n "$engine_version" ]; then minimum=16384; fi
[ "$available" -ge "$minimum" ] || fail "Свободно ${available} КиБ. Установщику нужно не менее ${minimum} КиБ"
tmpfree=$(df -Pk /tmp | awk 'END{print $4}')
need=4096
if [ "$minimum" -gt 16384 ]; then need=98304; fi
if [ "$pm" = opkg ] && [ -x /usr/libexec/podkop-xray ] && [ -n "$engine_version" ]; then
    if /usr/libexec/podkop-xray version | grep -q '^Xray 26[.]11[.]9 '; then xray_zip=; fi
    if [ -n "$xray_zip" ]; then need=98304; fi
fi
[ "$tmpfree" -ge "$need" ] || fail "Недостаточно места в /tmp, нужно $need КиБ"
say "OpenWrt $DISTRIB_RELEASE · $arch · $pm · Podkop ${podkop_version:-нет}"
if [ "$mode" = --check ]; then
    say "Проверка роутера пройдена. Доступность зависимостей проверяется при установке."
    exit
fi

work=$(mktemp -d /tmp/podkop-router.XXXXXX)
# Keep exact installed IPKs, including a locally patched build, for offline recovery.
save_ipk(){
    local name="$1" info="/usr/lib/opkg/info/$1" part path
    mkdir -p "$work/repack/control"
    for part in control conffiles postinst postinst-pkg preinst prerm prerm-pkg postrm; do
        if [ -f "$info.$part" ]; then cp "$info.$part" "$work/repack/control/$part"; fi
    done
    test -s "$work/repack/control/control"
    while IFS= read -r path; do
        if [ -f "$path" ] || [ -L "$path" ]; then printf '%s\n' "${path#/}"; fi
    done < "$info.list" >"$work/paths"
    test -s "$work/paths"
    (cd "$work/repack"
     printf '2.0\n' >debian-binary
     tar -czf control.tar.gz -C control .
     sed -i 's|^|./|' "$work/paths"
     tar -czf data.tar.gz -C / -T "$work/paths"
     tar -czf "$work/old/$name.ipk" debian-binary control.tar.gz data.tar.gz
     rm -f control/*)
}
save_package(){
    local name="$1" ver
    ver=$(installed "$name")
    if [ -z "$ver" ]; then echo "$name" >>"$work/absent"; return; fi
    if [ "$pm" = opkg ]; then save_ipk "$name"; return; fi
    if grep -qF " $name-$ver.apk " assets.txt; then
        fetch "$name-$ver.apk"
        cp "$work/$name-$ver.apk" "$work/old/"
    else
        (cd "$work/old"; apk fetch "$name=$ver") ||
            fail "Недоступен точный пакет $name=$ver для отката. Podkop продолжает работать."
    fi
}
health(){
    for n in $(seq 1 40); do
        if podkop_running && { [ "$(uci -q get podkop.main.proxy_config_type)" != subscription ] ||
            podkop clash_api get_proxies 2>/dev/null | jq -e '.proxies["main-out"].type=="Selector"' >/dev/null; } &&
            { [ ! -s /tmp/podkop-xhttp/config.json ] || pidof xray >/dev/null || pidof podkop-xray >/dev/null; }; then
            return 0
        fi
        sleep 1
    done
    return 1
}
restore_enabled(){
    if [ -x /etc/init.d/podkop ]; then
        if [ "$autostart" = 1 ]; then /etc/init.d/podkop enable; else /etc/init.d/podkop disable; fi
    fi
}
finish(){
    rc=$?
    trap - EXIT INT TERM HUP
    set +e
    if [ "$armed" = 1 ]; then
        say "Сбой. Восстанавливаю Podkop из $backup"
        failed=0
        if [ -x /etc/init.d/podkop ]; then /etc/init.d/podkop stop >/dev/null 2>&1; fi
        if [ "$packages" = 1 ]; then
            while read -r name; do
                [ -n "$(installed "$name")" ] || continue
                if [ "$pm" = opkg ]; then opkg remove --force-depends "$name" || failed=1
                else apk del "$name" || failed=1; fi
            done <"$work/absent"
            set -- "$work/old/"*."$ext"
            if [ -f "$1" ]; then
                if [ "$pm" = apk ]; then apk add --allow-untrusted "$@" || failed=1
                else opkg install --force-downgrade --force-reinstall "$@" || failed=1; fi
            fi
        fi
        while read -r path; do rm -f "/$path"; done <"$work/missing"
        tar -xzf "$backup" -C / || failed=1
        restore_enabled || failed=1
        if [ "$cron_enabled" = 0 ]; then /etc/init.d/cron disable; fi
        if [ "$cron_running" = 1 ]; then /etc/init.d/cron restart; else /etc/init.d/cron stop; fi
        /etc/init.d/rpcd restart
        if [ "$running" = 1 ]; then /etc/init.d/podkop restart && health || failed=1; fi
        if [ "$failed" = 1 ]; then
            say "Откат неполный. Проверьте службу. Файлы восстановления сохранены в $work"
            exit 1
        fi
        say "Прежнее состояние Podkop восстановлено."
        rc=1
    fi
    rm -f "$work"/old/* "$work"/repack/control/* "$work"/repack/*.gz "$work"/repack/debian-binary
    rmdir "$work/repack/control" "$work/repack" "$work/old" 2>/dev/null
    rm -f "$work"/*
    rmdir "$work" 2>/dev/null
    exit "$rc"
}
armed=0
packages=0
mkdir "$work/old"
: >"$work/absent"
trap finish EXIT
trap 'exit 1' INT TERM HUP

fetch() {
    row=$(awk -v name="$1" '$2==name{print $1, $3; exit}' assets.txt)
    [ -n "$row" ] || fail "Файл $1 отсутствует в манифесте"
    hash=${row%% *}
    url=${row#* }
    if [ -n "${PODKOP_PACKAGE_DIR:-}" ] && [ -f "$PODKOP_PACKAGE_DIR/$1" ]; then
        cp "$PODKOP_PACKAGE_DIR/$1" "$work/$1"
    else
        wget -q -T 20 -O "$work/$1" "$url" || fail "Не удалось загрузить $1. Можно передать его через PODKOP_PACKAGE_DIR=/путь"
    fi
    printf '%s  %s\n' "$hash" "$work/$1" | sha256sum -c - || fail "Не совпала SHA-256 для $1"
}
mkdir -p /tmp/podkop-subscriptions
exec 9>/tmp/podkop-subscriptions/lock
tries=0
until flock -n 9; do
    tries=$((tries+1))
    [ "$tries" -lt 120 ] || fail "Планировщик занят"
    sleep 1
done
set --
if [ "${podkop_version#v}" != 0.7.24-r1 ]; then fetch "$upstream"; set -- "$@" "$work/$upstream"; fi
if [ "${luci_version#v}" != 0.7.24-r1 ]; then fetch "$luci"; set -- "$@" "$work/$luci"; fi
if [ -z "$(installed luci-i18n-podkop-ru)" ]; then fetch "$i18n"; set -- "$@" "$work/$i18n"; fi
if [ -z "$engine_version" ]; then fetch "$engine"; set -- "$@" "$work/$engine"; fi
if [ -n "$xray_zip" ]; then fetch "$xray_zip"; fi

backup="/root/podkop-backup-$(date +%Y%m%d-%H%M%S).tar.gz"
set_backup() {
    list="$work/backup-list"
    for path in etc/config/podkop etc/config/dhcp etc/config/sing-box etc/config/xray \
      etc/podkop-xhttp usr/bin/podkop usr/lib/podkop etc/init.d/podkop etc/init.d/podkop-xhttp \
      usr/libexec/rpcd/podkop.subscription usr/libexec/rpcd/podkop.subscription-dashboard usr/libexec/podkop-xray \
      usr/share/rpcd/acl.d/podkop-subscriptions.json usr/share/rpcd/acl.d/podkop-subscription-dashboard.json \
      etc/crontabs/root www/luci-static/resources/view/podkop; do
        if [ -e "/$path" ]; then printf '%s\n' "$path"; fi
    done >"$list"
    : >"$work/missing"
    for path in etc/init.d/podkop-xhttp usr/libexec/podkop-xray usr/libexec/rpcd/podkop.subscription usr/libexec/rpcd/podkop.subscription-dashboard \
      usr/share/rpcd/acl.d/podkop-subscriptions.json usr/share/rpcd/acl.d/podkop-subscription-dashboard.json etc/crontabs/root \
      www/luci-static/resources/view/podkop/subscriptions.js www/luci-static/resources/view/podkop/dashboard-subscription.js \
      etc/podkop-xhttp/convert.uc etc/podkop-xhttp/run-xray etc/podkop-xhttp/prepare etc/podkop-xhttp/hook etc/podkop-xhttp/schedule \
      etc/podkop-xhttp/health.jq etc/podkop-xhttp/merge.uc etc/podkop-xhttp/dashboard-control etc/podkop-xhttp/version etc/podkop-xhttp/init.orig etc/podkop-xhttp/facade.orig; do
        if [ ! -e "/$path" ]; then echo "$path" >>"$work/missing"; fi
    done
    tar -czf "$backup" -C / -T "$list"
}
if [ "$#" -gt 0 ]; then
    if [ "${luci_version#v}" != 0.7.24-r1 ]; then save_package luci-app-podkop; fi
    if [ -z "$(installed luci-i18n-podkop-ru)" ]; then save_package luci-i18n-podkop-ru; fi
    if [ "${podkop_version#v}" != 0.7.24-r1 ]; then save_package podkop; fi
    if [ -z "$engine_version" ]; then
        save_package podkop-engine
        for old in sing-box sing-box-tiny; do
            if [ -n "$(installed "$old")" ]; then save_package "$old"; fi
        done
    fi
fi
[ -z "$(uci changes podkop 2>/dev/null)" ] || fail "Есть несохранённые изменения"
set_backup
tar -tzf "$backup" >/dev/null
remaining=$(df -Pk /etc | awk 'END{print $4}')
[ "$remaining" -ge 4096 ] || fail "Недостаточно места после создания копии"
say "Закрытая резервная копия: $backup"
running=0
podkop_running() {
    pidof sing-box >/dev/null && nft list table inet PodkopTable >/dev/null 2>&1
}
if podkop_running; then running=1; fi
autostart=0
if [ -x /etc/init.d/podkop ] && /etc/init.d/podkop enabled; then autostart=1; fi

cron_enabled=0; cron_running=0
if /etc/init.d/cron enabled; then cron_enabled=1; fi
if pidof crond >/dev/null; then cron_running=1; fi
if [ "$#" -gt 0 ] || { [ "$pm" = apk ] && [ -z "$(installed xray-core)" ]; } || { [ -n "$xray_zip" ] && ! command -v unzip >/dev/null; }; then
    "$pm" update
fi
if [ "$pm" = apk ] && [ -z "$(installed xray-core)" ]; then
    apk add xray-core
elif [ -n "$xray_zip" ]; then
    if ! command -v unzip >/dev/null; then opkg install unzip; fi
    unzip -p "$work/$xray_zip" xray >"$work/xray"
    chmod 755 "$work/xray"
    "$work/xray" help mldsa65 2>&1 | grep -q 'usage: xray mldsa65' || fail "Этот Xray не запустился или не поддерживает PQV"
    mkdir -p /usr/libexec
    if ! cmp -s "$work/xray" /usr/libexec/podkop-xray; then
        if ! cp "$work/xray" /usr/libexec/.podkop-xray.new; then
            rm -f /usr/libexec/.podkop-xray.new
            fail "Недостаточно места для записи Xray"
        fi
        chmod 755 /usr/libexec/.podkop-xray.new
        armed=1
        mv /usr/libexec/.podkop-xray.new /usr/libexec/podkop-xray
    fi
fi
if [ "$pm" = apk ]; then
    xray help mldsa65 2>&1 | grep -q 'usage: xray mldsa65' || fail "Репозиторий не предоставил Xray с поддержкой проверки PQV"
fi
command -v flock >/dev/null || fail "Отсутствует flock для планировщика"

armed=1
if [ "$running" = 1 ]; then /etc/init.d/podkop stop; fi
packages=1
if [ "$#" -gt 0 ]; then
    if [ "$pm" = apk ]; then
        apk add --allow-untrusted "$@" || fail "Пакеты не установились. Резервная копия: $backup"
    else
        # opkg requires explicit removal of the conflicting provider.
        if [ -z "$engine_version" ]; then
            for old in sing-box sing-box-tiny; do
                if [ -n "$(installed "$old")" ]; then
                    opkg remove --force-depends "$old"
                fi
            done
            opkg install "$work/$engine"
        fi
        opkg install "$@" || fail "Пакеты не установились. Резервная копия: $backup"
    fi
fi
[ -x /etc/init.d/podkop ] || fail "Podkop не установлен"
sing-box version | grep -q '1.14.10-pdk-r34' || fail "Движок не активен"
if podkop_running; then /etc/init.d/podkop stop; fi
sh setup-addon.sh 9>&-
restore_enabled
if [ "$running" = 1 ]; then /etc/init.d/podkop start; health || fail "Podkop не запустился"; fi
armed=0
say "Установлено. LuCI → Службы → Podkop. Обновите страницу через Ctrl+F5."
