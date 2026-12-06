#!/bin/bash
set -e

sudo modprobe xpad joydev 2>/dev/null || true
if lsusb | grep -qi "413d:2131"; then
    echo "413d 2131" | sudo tee /sys/bus/usb/drivers/xpad/new_id >/dev/null 2>&1 || true
fi

sudo iw dev wlan0 set power_save off 2>/dev/null || true

echo "[roboparty-autostart] Waiting up to 8s for /dev/ttyUSB0 and can0..can3..."
for i in $(seq 1 8); do
    if [ -e /dev/ttyUSB0 ] && [ -d /sys/class/net/can0 ] && [ -d /sys/class/net/can1 ] && [ -d /sys/class/net/can2 ] && [ -d /sys/class/net/can3 ]; then
        break
    fi
    sleep 1
done

for c in can0 can1 can2 can3; do
    if [ -d "/sys/class/net/$c" ]; then
        sudo ip link set "$c" down 2>/dev/null || true
        sudo ip link set "$c" type can bitrate 1000000 restart-ms 100
        sudo ip link set "$c" txqueuelen 1000
        sudo ip link set "$c" up
    fi
done

cd /home/sunrise/roboparty/roboparty_deploy
if [ ! -f install/setup.bash ]; then
    source /opt/ros/humble/setup.bash
    colcon build --symlink-install --base-paths src --packages-up-to roboparty_inference
fi

echo "[roboparty-autostart] Waiting up to 12s for IPv4 before starting ROS 2 nodes..."
for i in $(seq 1 12); do
    if ip -4 addr show scope global | grep -q "inet "; then break; fi
    sleep 1
done

screen -S inference_session -X quit 2>/dev/null || true
screen -S supermimic_session -X quit 2>/dev/null || true
screen -S joy_session -X quit 2>/dev/null || true
screen -S wifi_joy_session -X quit 2>/dev/null || true

screen -dmS supermimic_session /home/sunrise/roboparty/supermimic_watchdog.sh
screen -dmS joy_session /home/sunrise/roboparty/joy_watchdog.sh
screen -dmS wifi_joy_session /home/sunrise/roboparty/wifi_joy_watchdog.sh
sleep 2
echo "[roboparty-autostart] supermimic + joy + wifi_joy watchdog sessions started."
