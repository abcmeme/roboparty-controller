#!/bin/bash
cd /home/sunrise/roboparty/roboparty_deploy || exit 1
source /opt/ros/humble/setup.bash
source install/setup.bash
export RMW_IMPLEMENTATION=rmw_fastrtps_cpp
export RMW_FASTRTPS_USE_QOS_FROM_XML=1
export FASTRTPS_DEFAULT_PROFILES_FILE="/home/sunrise/roboparty/roboparty_deploy/assets/rt_fastdds_profile.xml"

while true; do
    ros2 run joy joy_node || true
    sleep 2
done
