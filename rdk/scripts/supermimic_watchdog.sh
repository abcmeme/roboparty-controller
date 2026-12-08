#!/bin/bash
RD=/home/sunrise/roboparty/roboparty_deploy
YAML="$RD/src/inference/robots/rpo/robot.yaml"
source /opt/ros/humble/setup.bash
source "$RD/install/setup.bash"
export RMW_IMPLEMENTATION=rmw_fastrtps_cpp
export RMW_FASTRTPS_USE_QOS_FROM_XML=1
export FASTRTPS_DEFAULT_PROFILES_FILE="$RD/assets/rt_fastdds_profile.xml"

cd /home/sunrise/supermimic_rpo/deploy_rpo || exit 1
P=policies; M=motions
WALK_MODEL="$RD/src/inference/robots/rpo/models/policy.onnx"
[ -f "$WALK_MODEL" ] || WALK_MODEL="$P/policy_official_walk.onnx"
[ -f "$WALK_MODEL" ] || WALK_MODEL="$P/walk.onnx"
DANCES="$M/victory_dance_macarena_change_direction_R_001__A321.npz $M/dance_hiphop_hip_hop_iv_R_001__A320.npz $M/dance_latino_jive_sequence_R_002__A312.npz"

while true; do
    for c in can0 can1 can2 can3; do
        if [ -d "/sys/class/net/$c" ] && ip -details link show "$c" | grep -qE "ERROR-PASSIVE|BUS-OFF|state DOWN"; then
            echo "[supermimic-watchdog] Recovering $c..."
            sudo ip link set "$c" down 2>/dev/null || true
            sudo ip link set "$c" type can bitrate 1000000 restart-ms 100
            sudo ip link set "$c" txqueuelen 1000
            sudo ip link set "$c" up
        fi
    done
    RUN=$(date +%Y%m%d_%H%M%S)
    mkdir -p logs
    echo "$RUN" > current_run
    touch cmds.txt
    echo "[supermimic-watchdog] Starting run_rpo.py (walk=$WALK_MODEL) log=live_${RUN}.log..."
    python3 -u run_rpo.py --backend real --robot-yaml "$YAML" --cmd-file cmds.txt \
      --unified $P/tracker.onnx interp $M/getup_back.npz interp $M/getup_front.npz --getup-timeout 45 --joy /joy \
      --getup $P/getup.onnx --v3 --fallback damp --dance $DANCES --flip $P/flip.onnx $M/backflip_x.npz --walk "$WALK_MODEL" \
      --log "logs/run_${RUN}.npz" > "live_${RUN}.log" 2>&1 &
    PID=$!
    echo "$PID" > show.pid
    wait "$PID" || true
    rm -f show.pid
    echo "[supermimic-watchdog] run_rpo.py exited. Respawning in 3 seconds..."
    sleep 3
done
