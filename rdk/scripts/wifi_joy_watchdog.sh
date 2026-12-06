#!/bin/bash
cd /home/sunrise/roboparty/roboparty_deploy || cd /home/sunrise/roboparty
source /opt/ros/humble/setup.bash
if [ -f /home/sunrise/roboparty/roboparty_deploy/install/setup.bash ]; then
    source /home/sunrise/roboparty/roboparty_deploy/install/setup.bash
fi
export RMW_IMPLEMENTATION=rmw_fastrtps_cpp
export RMW_FASTRTPS_USE_QOS_FROM_XML=1
export FASTRTPS_DEFAULT_PROFILES_FILE="/home/sunrise/roboparty/roboparty_deploy/assets/rt_fastdds_profile.xml"

sudo iw dev wlan0 set power_save off 2>/dev/null || true

while true; do
    echo "[wifi-watchdog] Starting wifi_joy_bridge.py on :8765 (WS) / :8766 (UDP)..."
    python3 -u /home/sunrise/roboparty/wifi_joy_bridge.py || true
    echo "[wifi-watchdog] wifi_joy_bridge.py exited. Respawning in 2 seconds..."
    sleep 2
done
