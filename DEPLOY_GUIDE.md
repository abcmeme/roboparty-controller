# RoboParty RPO（RDK X5）实机部署与手机遥控完整教程

本教程记录当前 **RoboParty RPO（23-DoF 人形机器人）+ RDK X5 + 手机 Flutter 遥控 App + 5 GHz 独立 AP 热点** 的完整实机部署方案，适用于新机复现、重装恢复及团队日常运维。

---

## 一、系统架构总览

```mermaid
flowchart LR
    Phone["Android 手机 App<br/>(rpo_mobile_controller)"]
    Pad["物理 Xbox 手柄<br/>(/dev/input/js0)"]
    AP["RDK 5 GHz AP 热点<br/>SSID: atom / 192.168.12.1"]
    Bridge["wifi_joy_bridge.py<br/>WS :8765 / UDP :8766<br/>(screen: wifi_joy_session)"]
    JoyNode["ROS 2 joy_node<br/>(screen: joy_session)"]
    RPO["run_rpo.py (SuperMimic)<br/>官方行走 policy.onnx<br/>+ 3支舞蹈 + 躺/趴起身<br/>(screen: supermimic_session)"]
    HW["23 关节电机 (can0~can3)<br/>+ IMU (/dev/ttyUSB0)"]
    Mac["开发机 (Mac/PC)<br/>有线 eth0: 192.168.127.10<br/>或无线 AP: 192.168.12.1"]

    Phone <-- "5 GHz Wi-Fi (低延迟直连)" --> AP
    AP <--> Bridge
    Bridge -- "/joy (frame_id=wifi_joy)" --> RPO
    Pad --> JoyNode -- "/joy (物理手柄)" --> RPO
    RPO -- "/rpo_telemetry (10 Hz)" --> Bridge
    RPO <--> HW
    Mac -. "SSH 调试" .-> RPO
```

### 核心特性
- **官方行走 + 扩展动作融合**：按 `B` 启动推理后默认直接进入官方 `roboparty_deploy` 行走模型（`policy.onnx`，速度上限 `vx ∈ [-0.4, 0.6]`、`vy ∈ [-0.4, 0.4]`、`wz ∈ [-0.8, 0.8]`）；同时支持 SuperMimic 的 **站立/躺趴自动起身** 与 **3 支舞蹈**（后空翻已在服务端与 App 双端安全禁用）。
- **熟悉的 `X → A → B` 安全状态机**：开机安全保持 `OFF`（电机不使能，IMU 持续上报）→ `X` 使能阻尼 → `A` 4 秒平滑站立复位 → `B` 启动/暂停推理；红色 **急停（E-STOP）** 严格幂等下电。
- **手机与物理手柄无冲突并行**：`run_rpo.py` 对 `/joy` 做来源分离仲裁，物理手柄静止时的 20 Hz 零帧不会覆盖手机摇杆输入；手机断连或超时 0.90 s 自动清零速度。
- **独立 5 GHz AP 热点（开机自启）**：RDK X5 自身发射 5 GHz 信道 149 热点 `atom`，避开 2.4 GHz 与 USB 3.0 干扰，实测 0% 丢包、最低延迟约 3.5 ms，且与有线网口（`192.168.127.10`）互不干扰。

---

## 二、环境与前提条件

### 1. 硬件清单
- RoboParty RPO 23-DoF 机器人（主控：地瓜/地平线 **RDK X5**，Ubuntu 22.04 `PREEMPT_RT` 内核）
- 4 路 USB-CAN（`can0` 左腿、`can1` 右腿+躯干、`can2` 左臂、`can3` 右臂）与串口 IMU（`/dev/ttyUSB0`）
- Android 手机（安装遥控 App）
- 可选：有线网线（调试强烈推荐）、USB 无线 Xbox 手柄

### 2. RDK X5 已有基础目录与依赖
确认以下基础环境与模型已就位：
- ROS 2 Humble：`/opt/ros/humble/setup.bash`
- 官方部署仓库（已 `colcon build` 生成 `install/setup.bash` 与 `robot_py`）：
  - `/home/sunrise/roboparty/roboparty_deploy`
  - 官方行走模型：`/home/sunrise/roboparty/roboparty_deploy/src/inference/robots/rpo/models/policy.onnx`
  - 机器人配置：`/home/sunrise/roboparty/roboparty_deploy/src/inference/robots/rpo/robot.yaml`
  - FastDDS 配置：`/home/sunrise/roboparty/roboparty_deploy/assets/rt_fastdds_profile.xml`
  - AP 工具源码：`/home/sunrise/roboparty/roboparty_deploy/tools/create_ap/`
- SuperMimic 控制目录：`/home/sunrise/supermimic_rpo/deploy_rpo/`
  - 必需策略：`policies/tracker.onnx`、`policies/getup.onnx`、`policies/flip.onnx`
  - 必需动作：`motions/getup_back.npz`、`motions/getup_front.npz`、`motions/lafan_prone.npz`、`motions/backflip_x.npz`、`motions/victory_dance_macarena_change_direction_R_001__A321.npz`、`motions/dance_hiphop_hip_hop_iv_R_001__A320.npz`、`motions/dance_latino_jive_sequence_R_002__A312.npz`
- 系统依赖包：
  ```bash
  # 检查系统网络与守护工具
  which screen hostapd dnsmasq iptables ip iw nmcli
  # 检查 Python 依赖（如缺 websockets 可 pip3 install websockets）
  python3 -c "import websockets, onnxruntime, numpy, rclpy, robot_py; print('OK')"
  ```

### 3. 开发机（仅重新编译 App 时需要）
- Flutter SDK（Dart `^3.11.4`）与 Android SDK / `adb`
- 本仓库目录结构：
  - 手机 App 源码：`rpo_mobile_controller/`
  - Wi-Fi 桥接脚本：`rdk/bridge/wifi_joy_bridge.py`
  - RDK 改造控制脚本：`rdk/supermimic_deploy/`
  - RDK 守护与 AP 配置：`rdk/scripts/` 与 `rdk/ap/`

---

## 三、第一步：连接 RDK X5

支持以下两种稳定接入方式（默认账号 `sunrise`，密码 `sunrise`）：

1. **有线网口直连（最推荐，调试与手机无线控制互不干扰）**：
   - 用网线直连电脑和机器人 `eth0`
   - 电脑对应有线网卡配置静态 IP：`192.168.127.100`，子网掩码 `255.255.255.0`
   - SSH 登录：`ssh sunrise@192.168.127.10`
2. **连接机器人 AP 热点**：
   - 电脑连 Wi-Fi `atom`（密码 `jujujuju`）
   - SSH 登录：`ssh sunrise@192.168.12.1`

> 若新机尚未切 AP，先通过当前局域网 IP 登录。

---

## 四、第二步：部署控制服务与开机自启

> **安全注意**：切勿在机器人站立/使能状态下直接重启 `run_rpo.py`。部署或重启控制进程前，请先确保机器人已趴稳或已吊装保护、电机处于下电（`OFF`）状态。

### 1. 上传 Wi-Fi 桥接脚本到 RDK X5
在开发机仓库根目录执行：
```bash
scp rdk/bridge/wifi_joy_bridge.py sunrise@192.168.127.10:/home/sunrise/roboparty/wifi_joy_bridge.py
ssh sunrise@192.168.127.10 'chmod +x /home/sunrise/roboparty/wifi_joy_bridge.py'
```

> 若新机需要同步改造后的 `run_rpo.py`、`walk.py`、`start_show.sh`，请将其覆盖至 `/home/sunrise/supermimic_rpo/deploy_rpo/`（建议首次覆盖前先保留 `.bak_orig` 备份）。

### 2. 创建 SuperMimic 控制守护脚本（`supermimic_watchdog.sh`）
在 RDK X5 上创建 `/home/sunrise/roboparty/supermimic_watchdog.sh`（自动恢复 CAN 总线故障、默认加载官方行走 `policy.onnx`、进程异常 3 秒自动拉起）：

```bash
cat << 'EOF' > /home/sunrise/roboparty/supermimic_watchdog.sh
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
EOF
chmod +x /home/sunrise/roboparty/supermimic_watchdog.sh
```

### 3. 创建手机 Wi-Fi 桥接守护脚本（`wifi_joy_watchdog.sh`）
```bash
cat << 'EOF' > /home/sunrise/roboparty/wifi_joy_watchdog.sh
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
EOF
chmod +x /home/sunrise/roboparty/wifi_joy_watchdog.sh
```

### 4. 配置统一开机启动脚本（`autostart_boot.sh`）
> 注意：官方 `inference_node` 与 `run_rpo.py` 共用 `can0~can3`，**不可同时运行**。开机脚本只拉起 `supermimic_session`、`joy_session` 和 `wifi_joy_session`。

```bash
[ -f /home/sunrise/roboparty/autostart_boot.sh.bak_orig ] || \
  cp /home/sunrise/roboparty/autostart_boot.sh /home/sunrise/roboparty/autostart_boot.sh.bak_orig

cat << 'EOF' > /home/sunrise/roboparty/autostart_boot.sh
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
EOF
chmod +x /home/sunrise/roboparty/autostart_boot.sh
```

确认开机服务已启用：
```bash
sudo systemctl enable roboparty-deploy.service
```

---

## 五、第三步：部署 RDK 5 GHz Wi-Fi AP 热点（开机自启）

使用机器人自身发射 **5 GHz 热点**（默认 SSID `atom`，密码 `jujujuju`，网关 `192.168.12.1`），可彻底消除中转热点抖动和 2.4 GHz 干扰。

### 1. 安装 `create_ap` 与三档配置
在 RDK X5 上执行：

```bash
SRC=/home/sunrise/roboparty/roboparty_deploy/tools/create_ap

# 备份 NetworkManager.conf（便于一键切回普通 Wi-Fi）
[ -f /etc/NetworkManager/NetworkManager.conf.bak_before_ap ] || \
  sudo cp /etc/NetworkManager/NetworkManager.conf /etc/NetworkManager/NetworkManager.conf.bak_before_ap

# 安装 create_ap 主程序
sudo install -Dm755 "$SRC/create_ap" /usr/bin/create_ap

# 档位 1（默认首选）：5 GHz 信道 149 / 40 MHz / 802.11ac
sudo tee /etc/create_ap_5g_ht40.conf >/dev/null <<'EOF'
CHANNEL=149
GATEWAY=192.168.12.1
WPA_VERSION=2
ETC_HOSTS=0
DHCP_DNS=gateway
NO_DNS=0
NO_DNSMASQ=0
HIDDEN=0
MAC_FILTER=0
MAC_FILTER_ACCEPT=/etc/hostapd/hostapd.accept
ISOLATE_CLIENTS=0
SHARE_METHOD=nat
IEEE80211N=1
IEEE80211AC=1
HT_CAPAB=[HT40+]
VHT_CAPAB=
DRIVER=nl80211
NO_VIRT=1
COUNTRY=CN
FREQ_BAND=5
NEW_MACADDR=
DAEMONIZE=0
NO_HAVEGED=0
WIFI_IFACE=wlan0
INTERNET_IFACE=eth0
SSID=atom
PASSPHRASE=jujujuju
USE_PSK=0
EOF

# 档位 2（备用）：5 GHz 信道 149 / 20 MHz
sudo tee /etc/create_ap_5g_20m.conf >/dev/null <<'EOF'
CHANNEL=149
GATEWAY=192.168.12.1
WPA_VERSION=2
ETC_HOSTS=0
DHCP_DNS=gateway
NO_DNS=0
NO_DNSMASQ=0
HIDDEN=0
MAC_FILTER=0
MAC_FILTER_ACCEPT=/etc/hostapd/hostapd.accept
ISOLATE_CLIENTS=0
SHARE_METHOD=nat
IEEE80211N=1
IEEE80211AC=0
HT_CAPAB=
VHT_CAPAB=
DRIVER=nl80211
NO_VIRT=1
COUNTRY=CN
FREQ_BAND=5
NEW_MACADDR=
DAEMONIZE=0
NO_HAVEGED=0
WIFI_IFACE=wlan0
INTERNET_IFACE=eth0
SSID=atom
PASSPHRASE=jujujuju
USE_PSK=0
EOF

# 档位 3（官方保底）：2.4 GHz 信道 6
sudo cp "$SRC/create_ap_sunrise.conf" /etc/create_ap_24g.conf
sudo bash -c 'echo "" >> /etc/create_ap_24g.conf'

# 默认启用 5 GHz 档位
sudo cp /etc/create_ap_5g_ht40.conf /etc/create_ap.conf
```

### 2. 安装加固版 `create_ap.service`（防冷启动/硬断电异常）
RDK X5 的 `/tmp` 位于根磁盘（非 tmpfs），且 `wlan0` 是 SDIO 网卡（`aicwf_sdio`）。通过 `ExecStartPre` 自动等待网卡就绪并清理断电残留锁文件：

```bash
sudo tee /etc/systemd/system/create_ap.service >/dev/null <<'EOF'
[Unit]
Description=Create AP Service
After=network.target NetworkManager.service
StartLimitIntervalSec=0

[Service]
Type=simple
ExecStartPre=/bin/bash -c 'for i in $(seq 1 15); do [ -d /sys/class/net/wlan0 ] && break; sleep 1; done; rm -rf /tmp/create_ap.*.conf.* /tmp/create_ap.common.conf /tmp/create_ap.*.lock 2>/dev/null || true'
ExecStart=/usr/bin/create_ap --config /etc/create_ap.conf
KillSignal=SIGINT
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

# 禁用冲突的系统 dnsmasq.service（create_ap 会自带专用 dnsmasq 实例）
sudo systemctl disable dnsmasq.service 2>/dev/null || true
sudo systemctl daemon-reload
sudo systemctl enable create_ap.service
```

### 3. 安装一键模式切换脚本（`wifi_mode.sh`）
```bash
cat << 'EOF' > /home/sunrise/roboparty/wifi_mode.sh
#!/bin/bash
set -euo pipefail
CMD="${1:-status}"
case "$CMD" in
    ap)
        sudo systemctl enable create_ap.service
        sudo systemctl restart create_ap.service
        echo "Switched to AP mode (SSID=atom, IP=192.168.12.1)."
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
EOF
chmod +x /home/sunrise/roboparty/wifi_mode.sh
```

立即拉起 AP（若当前通过无线 SSH 连接，拉起后原无线 IP 会断开，请改连热点 `atom` 或有线网口）：
```bash
sudo systemctl start create_ap.service
```

---

## 六、第四步：编译与安装 Android 手机遥控 App

### 方式 A：直接安装已构建 APK
直接使用本仓库已构建好的正式安装包（约 46 MB）：
- `rpo_mobile_controller/build/app/outputs/flutter-apk/app-release.apk`

可通过微信/文件传输助手/数据线拷贝到 Android 手机安装，或用 ADB 安装：
```bash
adb install -r rpo_mobile_controller/build/app/outputs/flutter-apk/app-release.apk
```

### 方式 B：修改源码后重新编译
```bash
cd rpo_mobile_controller
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```
生成路径：`rpo_mobile_controller/build/app/outputs/flutter-apk/app-release.apk`。

---

## 七、第五步：日常上电与安全操作流程

### 1. 手机连接机器人
1. 机器人通电启动，等待约 **15–25 秒**，让 AP 热点与 3 个控制服务完成自启。
2. 手机 Wi-Fi 连接 **`atom`**（密码 **`jujujuju`**）。
   - 若手机提示 **“当前 WLAN 无法访问互联网”**，必须点 **“保持连接”**。
3. 打开手机遥控 App：
   - 点击 **「自动扫描局域网」**，或手动填写 IP **`192.168.12.1`**、端口 **`8765`** 后点连接。

### 界面预览

![RoboParty RPO 手机遥控界面](./docs/images/controller_ui.jpg)

### 2. 标准控制顺序（`X → A → B`）
1. **电机检测（可选）**：点右上角「电机检测」，确认 **23/23 关节电机在线正常**。
2. **`1. 使能 (X)`**：解除下电状态，进入阻尼保护（`DAMP`）。
3. **`2. 站立复位 (A)`**：机器人用 **4 秒** 平滑插值到标准站姿（`RESET`）；若机器人在地上躺/趴着，也可直接跳到第 4 步触发自动起身。
4. **`3. 启动推理 (B)`**：
   - 若机器人已站立：直接进入 **官方行走模型（`policy.onnx`）**，推左右摇杆即可前后/横移/转向。
   - 若机器人躺/趴在地上（直立余弦 `< 0.75`）：自动按 IMU 朝向选择 **仰卧起身（`getup_back`）** 或 **俯卧起身（`getup_front`）**，起身后自动切入行走待命。
   - 再次按 **`B`**：暂停推理回到阻尼（`DAMP`）。
5. **红色 `E-STOP` 急停**：随时一键下电（`OFF`），严格幂等，反复点击不会误重新使能。

### 3. 舞蹈与动作安全空间参考
App 中 3 支舞蹈均设置了 **0.55 秒长按防误触**；触发前请先确保机器人已进入推理（`RUN`）且周围留足安全场地：

| App 按钮 | 对应动作 | 时长 | 最大实测位移半径 | 旋转/姿态特征 | 建议净空场地 |
| --- | --- | --- | --- | --- | --- |
| **舞蹈 1 · 胜利舞** | Macarena（原地转身） | 16.8 s | ~0.09 m | 约 90° 转向，最稳 | ≥ 1.5 m × 1.5 m |
| **舞蹈 2 · 街舞** | Hip-Hop IV | 15.5 s | ~0.49 m（左前） | 含 360° 旋转 | ≥ 2.0 m × 2.0 m |
| **舞蹈 3 · 拉丁舞** | Latino Jive | 23.8 s | ~0.94 m（右前） | >360° 旋转、46° 前倾与跳步 | ≥ 2.5 m × 2.5 m |
| **站立 / 起身** | `getup_back` / `getup_front` | 视姿态 | 原地 | 不翻身直接沿当前面撑起 | 周围 1.2 m 无硬障碍 |

> **安全说明**：后空翻（`backflip` / `LB+RB`）已在 `run_rpo.py` 与 `wifi_joy_bridge.py` 双端硬拦截，不会下发执行。

---

## 八、第六步：上线验证清单与故障排查

### 1. 一键健康检查（在 RDK X5 执行）
```bash
# 1) 三个后台 screen 会话必须同时在线（且不能有 inference_session）
screen -ls
# 预期：supermimic_session、wifi_joy_session、joy_session

# 2) ROS 2 话题连通性（发布者与订阅者数量匹配）
source /opt/ros/humble/setup.bash
ros2 topic info /joy           # 预期 Publisher: 2, Subscription: 1
ros2 topic info /rpo_telemetry # 预期 Publisher: 1, Subscription: 1

# 3) AP 热点状态与在线手机
/home/sunrise/roboparty/wifi_mode.sh status
iw dev wlan0 station dump

# 4) WebSocket 端口监听与当前连接
ss -tanp | grep 8765

# 5) 查看最新控制日志
ls -t /home/sunrise/supermimic_rpo/deploy_rpo/live_*.log | head -n 1 | xargs tail -n 30
```

### 2. 常见问题速查

| 现象 | 原因 | 处理方式 |
| --- | --- | --- |
| 重启后 App 连上了但看不到跳舞/起身按钮 | `autostart_boot.sh` 误启动了旧版 `inference_session` 而非 `supermimic_session` | 检查 `screen -ls`，按本文第四步更新 `autostart_boot.sh` 并重启服务 |
| 手机能连上，但推摇杆机器人不动 | 1）未按 `X → A → B` 启动推理；2）旧版 `run_rpo.py` 被物理手柄 20 Hz 零帧覆盖 | 确认 App 顶部显示 `RUN / 行走模式`，并核对 `run_rpo.py` 已采用 `JOY_PAD / JOY_WIFI` 源分离仲裁 |
| 手机连上 `atom` 后 App 仍连不上 `192.168.12.1` | Android 系统因热点无外网自动把流量切到了 4G/5G | 在手机 Wi-Fi 弹窗选「保持连接」，或临时关闭手机移动数据测试 |
| 手机频繁断连 / 延迟几百毫秒 | 仍在连 2.4 GHz 路由器或手机中转热点 | 运行 `/home/sunrise/roboparty/wifi_mode.sh status` 确认 `wlan0` 处于 `type AP`、`channel 149 (5745 MHz)` |
| 电机总电源瞬断后控制中断 | `run_rpo.py` 捕获 CAN 离线保护后自动回落 `OFF` | 检查 48V 电机供电与急停开关，恢复供电后在 App 重新 `X → A → B` 即可，无需重启主板 |
| 需要临时让 RDK 连外网下载依赖 | AP 模式下 `wlan0` 用于发热点 | 方式 1：插网线到 `eth0`；方式 2：执行 `/home/sunrise/roboparty/wifi_mode.sh sta` 切回普通 Wi-Fi，用完再执行 `/home/sunrise/roboparty/wifi_mode.sh ap` |
| 需要临时切回官方纯行走推理节点 | 对比测试官方 `roboparty_inference` | 停掉 `supermimic_session`（`screen -S supermimic_session -X quit`），用备份 `autostart_boot.sh.bak_orig` 或手动启动 `inference_watchdog.sh` |
