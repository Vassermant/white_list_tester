#!/usr/bin/env bash

UA="Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/131.0.0.0 Mobile Safari/537.36"

command -v curl >/dev/null 2>&1 || { echo "Ошибка: curl не установлен. Выполните: pkg install -y curl"; exit 1; }

G1=(ya.ru vk.com ok.ru mail.ru ozon.ru wildberries.ru avito.ru dzen.ru rutube.ru 2gis.ru)
G2=(habr.com 4pda.to ixbt.com dns-shop.ru github.com google.com wikipedia.org stackoverflow.com docker.com cloudflare.com)
G3=(youtube.com discord.com x.com instagram.com facebook.com rutracker.org meduza.io proton.me signal.org torproject.org)

echo "⏳ Диагностика сети (~5 сек)..."

VPN="выкл."
ls /sys/class/net 2>/dev/null | grep -qE '^(tun|wg|ppp)' && VPN="⚠️ ВКЛЮЧЕН (тест недостоверен!)"

ISP=$(curl -s --connect-timeout 2 --max-time 3 "http://ip-api.com/line/?fields=as,city" | tr '\n' ' ' | sed 's/ $//')

test_group() {
    local tmp
    tmp=$(mktemp -d)
    local arr=("$@")
    for i in "${!arr[@]}"; do
        (
            code=$(curl -s -o /dev/null -w "%{http_code}" -A "$UA" --connect-timeout 3 --max-time 4 "https://${arr[$i]}")
            [ "$code" != "000" ] && echo 1 > "$tmp/$i"
        ) &
    done
    wait
    local ok
    ok=$(ls -1 "$tmp" | wc -l | tr -d ' ')
    rm -rf "$tmp"
    echo "$ok"
}

check_tls_probe() {
    local host="$1" port="$2" ip="$3" out
    out=$(curl -v -I --connect-timeout 3 --max-time 5 --resolve "$host:$port:$ip" "https://$host:$port" 2>&1)
    if echo "$out" | grep -qE "TLSv1\.[23] \(IN\)|unrecognized name|certificate verify failed"; then
        echo "TLS_OK"
    elif echo "$out" | grep -q "Connected to"; then
        echo "TCP_ONLY"
    else
        echo "DROP"
    fi
}

C1=$(test_group "${G1[@]}")
C2=$(test_group "${G2[@]}")
C3=$(test_group "${G3[@]}")

S1=$(check_tls_probe "ya.ru" "443" "1.1.1.1")
S8=$(check_tls_probe "ya.ru" "443" "8.8.8.8")

if [ "$C2" -ge 7 ]; then
    VERDICT="🟢 СЦЕНАРИЙ 1: Штатный режим (обычный DPI РКН). Белые списки ВЫКЛЮЧЕНЫ."
elif [ "$C1" -ge 6 ] && { [ "$S1" = "TLS_OK" ] || [ "$S8" = "TLS_OK" ]; }; then
    VERDICT="🟡 СЦЕНАРИЙ 2: Мягкий БС (фильтр только по SNI). Зарубежные IP открыты."
elif [ "$C1" -ge 5 ] && [ "$S1" = "DROP" ] && [ "$S8" = "DROP" ]; then
    VERDICT="🔴 СЦЕНАРИЙ 3: Жесткий БС (фильтр IP/CIDR + SNI). Зарубежные IP отрезаны."
elif [ "$C1" -le 2 ]; then
    VERDICT="⚫ СЦЕНАРИЙ 4: Полный шатдаун или нет связи."
else
    VERDICT="⚪ СМЕШАННЫЙ РЕЖИМ: Проверьте, выключен ли Wi-Fi."
fi

echo "────────────────────────────────────"
echo "Оператор : ${ISP:-не определен}"
echo "VPN      : $VPN"
echo "БС РФ: $C1/10 | Обычные: $C2/10 | DPI: $C3/10"
echo "SNI 1.1.1.1: $S1 | 8.8.8.8: $S8"

if [ "$#" -gt 0 ]; then
    echo "────────────────────────────────────"
    for arg in "$@"; do
        clean="${arg#http://}"
        clean="${clean#https://}"
        clean="${clean%%/*}"
        host="${clean%%:*}"
        port="${clean#*:}"
        [ "$host" = "$port" ] && port=""

        if [[ "$host" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
            if [ -n "$port" ]; then
                RES=$(check_tls_probe "ya.ru" "$port" "$host")
                echo "IP    : $host:$port (SNI ya.ru) -> $RES"
            else
                V443=$(check_tls_probe "ya.ru" "443" "$host")
                V8443=$(check_tls_probe "github.com" "8443" "$host")
                echo "IP    : $host -> 443(SNI ya.ru)=$V443 | 8443=$V8443"
            fi
        else
            tport="${port:-443}"
            DCODE=$(curl -s -o /dev/null -w "%{http_code}" --connect-timeout 3 --max-time 5 "https://$host:$tport/")
            [ "$DCODE" != "000" ] && DRES="OK ($DCODE)" || DRES="DROP"
            echo "Домен : https://$host:$tport -> $DRES"
        fi
    done
fi

echo "────────────────────────────────────"
echo "ВЕРДИКТ  : $VERDICT"
echo "────────────────────────────────────"