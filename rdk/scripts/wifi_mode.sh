#!/bin/bash
set -euo pipefail
CMD="${1:-status}"
case "$CMD" in
    ap)
        sudo systemctl enable create_ap.service
        sudo setsid /home/sunrise/roboparty/switch_to_ap.sh >/dev/null 2>&1 < /dev/null &
        echo "Scheduled switch to AP mode (SSID=atom, IP=192.168.12.1)."
        ;;
    sta)
        sudo systemctl stop create_ap.service || true
        sudo systemctl disable create_ap.service || true
        if [ -f /etc/NetworkManager/NetworkManager.conf.bak_before_ap ]; then
            sudo cp /etc/NetworkManager/NetworkManager.conf.bak_before_ap /etc/NetworkManager/NetworkManager.conf
        fi
        sudo systemctl reload NetworkManager 2>/dev/null || sudo systemctl restart NetworkManager || true
        sleep 2
        sudo nmcli dev set wlan0 managed yes || true
        sudo nmcli dev connect wlan0 || true
        echo "Switched back to STA Wi-Fi mode."
        ;;
    status)
        echo "create_ap.service: $(systemctl is-active create_ap.service 2>/dev/null || true) (enabled: $(systemctl is-enabled create_ap.service 2>/dev/null || true))"
        iw dev wlan0 info 2>/dev/null || true
        ip -4 addr show wlan0 2>/dev/null || true
        ;;
    *)
        echo "Usage: $0 {ap|sta|status}"
        exit 1
        ;;
esac
