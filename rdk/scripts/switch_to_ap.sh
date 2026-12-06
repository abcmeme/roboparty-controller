#!/bin/bash
set -u
LOG=/home/sunrise/roboparty/switch_to_ap.log
exec > "$LOG" 2>&1

echo "[$(date '+%F %T')] Starting safe AP cutover (waiting 2s for SSH to finish)..."
sleep 2

check_ap_up() {
    local ok=0
    for i in $(seq 1 12); do
        if ip -4 addr show wlan0 2>/dev/null | grep -q "192.168.12.1" \
           && pgrep -x hostapd >/dev/null 2>&1 \
           && pgrep -x dnsmasq >/dev/null 2>&1; then
            sleep 3
            if ip -4 addr show wlan0 2>/dev/null | grep -q "192.168.12.1" \
               && pgrep -x hostapd >/dev/null 2>&1; then
                ok=1
                break
            fi
        fi
        sleep 1
    done
    return $((1 - ok))
}

try_tier() {
    local name="$1"
    local conf="$2"
    echo "[$(date '+%F %T')] Trying tier: $name ($conf)"
    systemctl stop create_ap.service 2>/dev/null || true
    sleep 1
    cp "$conf" /etc/create_ap.conf
    systemctl start create_ap.service
    if check_ap_up; then
        echo "[$(date '+%F %T')] SUCCESS on tier: $name"
        iw dev wlan0 set power_save off 2>/dev/null || true
        iw dev wlan0 info || true
        ip -4 addr show wlan0 || true
        systemctl is-active create_ap.service || true
        return 0
    else
        echo "[$(date '+%F %T')] FAILED tier: $name"
        journalctl -u create_ap.service -n 25 --no-pager || true
        return 1
    fi
}

if try_tier "5GHz-ch149-HT40" /etc/create_ap_5g_ht40.conf; then
    exit 0
fi
if try_tier "5GHz-ch149-20MHz" /etc/create_ap_5g_20m.conf; then
    exit 0
fi
if try_tier "2.4GHz-ch6-official" /etc/create_ap_24g.conf; then
    exit 0
fi

echo "[$(date '+%F %T')] ALL AP tiers failed! Rolling back to STA Wi-Fi..."
systemctl stop create_ap.service 2>/dev/null || true
systemctl disable create_ap.service 2>/dev/null || true
if [ -f /etc/NetworkManager/NetworkManager.conf.bak_before_ap ]; then
    cp /etc/NetworkManager/NetworkManager.conf.bak_before_ap /etc/NetworkManager/NetworkManager.conf
fi
systemctl reload NetworkManager 2>/dev/null || systemctl restart NetworkManager 2>/dev/null || true
sleep 2
nmcli dev set wlan0 managed yes 2>/dev/null || true
nmcli dev connect wlan0 2>/dev/null || true
echo "[$(date '+%F %T')] Rollback finished."
ip -4 addr show wlan0 || true
