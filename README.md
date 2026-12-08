<div align="center">

# RoboParty RPO Mobile Controller & Locomotion Stack

**23-DoF 人形机器人实机手机遥控 App · 走路 / 跳舞 / 躺趴自动起身运控 · RDK X5 5 GHz AP 桥接套件**

[![Robot](https://img.shields.io/badge/Robot-RoboParty_RPO_23--DoF-0ea5e9?style=flat-square)](#系统架构)
[![Platform](https://img.shields.io/badge/SBC-RDK_X5_·_ROS_2_Humble-2563eb?style=flat-square)](#系统架构)
[![App](https://img.shields.io/badge/Mobile_App-Flutter_Android-0284c7?style=flat-square)](#手机遥控界面)
[![Control](https://img.shields.io/badge/Control-50Hz_CAN_·_5GHz_AP_3.5ms-10b981?style=flat-square)](#核心亮点)
[![Locomotion](https://img.shields.io/badge/Locomotion-Walk_+_3_Dances_+_Auto_Get--Up-8b5cf6?style=flat-square)](#运控模型与动作清单)

[实机演示](#实机演示) · [核心亮点](#核心亮点) · [系统架构](#系统架构) · [运控与动作](#运控模型与动作清单) · [快速部署](#快速部署) · [安全操作](#日常使用与安全流程) · [故障排查](#常见排查) · [完整部署手册](./DEPLOY_GUIDE.md)

</div>

---

## 实机演示

<div align="center">

[![RoboParty RPO 手机遥控实机演示（点击查看高清原视频）](./docs/media/demo_preview.gif)](./docs/media/demo.mp4)

**手机 App 经 5 GHz 独立热点直连 RDK X5 实机遥控演示**  
[查看 / 下载完整高清有声视频 `docs/media/demo.mp4`（960×540 · 30 fps · H.264 · 28.4 s）](./docs/media/demo.mp4)

</div>

### 手机遥控界面

<div align="center">
  <img src="./docs/images/controller_ui.jpg" alt="RoboParty RPO 手机遥控界面" width="92%" />
  <br />
  <sub>实机在线界面（192.168.12.1 · 13 ms · 行走中 · CAN 50 Hz）：双虚拟摇杆、10 Hz IMU 姿态球、X→A→B 控制条、舞蹈/起身面板、23 关节电机检测与实时日志</sub>
</div>

---

## 核心亮点

| 维度 | 特性说明 |
| --- | --- |
| **开箱即用全套运控** | 完整内置 **官方行走模型（`policy_official_walk.onnx`）** + **SuperMimic 统一运动追踪器（`tracker.onnx`）**、全部推理源码与 3 支舞蹈 / 仰卧 / 俯卧起身参考动作 |
| **低延迟 5 GHz 直连** | RDK X5 开机自启 5 GHz AP 热点（`atom` / `192.168.12.1`），避开 2.4 GHz 与 USB 3.0 干扰，实测 **0% 丢包、最低 3.5 ms RTT**，并与有线调试网口（`192.168.127.10`）并行互不干扰 |
| **手机 + 手柄无冲突共存** | `/joy` 采用来源分离仲裁（`JOY_PAD` / `JOY_WIFI`），物理 Xbox 手柄静止时的 20 Hz 零帧不会覆盖手机摇杆；手机断连或超时 **0.90 s** 自动清零速度 |
| **多层实机安全保护** | 严格 `OFF → DAMP → RESET(4s) → RUN` 状态机；红色 **E-STOP** 幂等下电；舞蹈 **0.55 s 长按防误触**；后空翻双端硬拦截；CAN 断电/单电机离线安全回落 `OFF` 不崩进程 |
| **现场运维一体化** | 手机端内置 **23 关节电机在线检测**、**实时日志查看**、**UDP 一键局域网扫描**；RDK 端配置 3 路 `watchdog` 自动守护与硬断电残留清理 |

---

## 系统架构

```mermaid
flowchart LR
    Phone["Android 手机 App\n(rpo_mobile_controller)"]
    Pad["物理 Xbox 手柄\n(/dev/input/js0)"]
    AP["RDK 5 GHz AP 热点\nSSID: atom / 192.168.12.1"]
    Bridge["wifi_joy_bridge.py\nWS :8765 / UDP :8766"]
    Joy["ROS 2 joy_node"]
    RPO["run_rpo.py (50 Hz)\n官方行走 + SuperMimic 舞蹈/起身"]
    HW["23 关节电机 (can0~can3)\n+ IMU (/dev/ttyUSB0)"]
    Dev["开发机 (Mac/PC)\n有线 eth0: 192.168.127.10"]

    Phone <-- "5 GHz Wi-Fi 直连" --> AP
    AP <--> Bridge
    Bridge -- "/joy (wifi_joy)" --> RPO
    Pad --> Joy -- "/joy (gamepad)" --> RPO
    RPO -- "/rpo_telemetry (10 Hz)" --> Bridge
    RPO <--> HW
    Dev -. "SSH 并行调试" .-> RPO
```

### 控制状态机（`X → A → B`）

```mermaid
stateDiagram-v2
    [*] --> OFF : 上电安全待机 (电机泄力 / IMU 在线)
    OFF --> DAMP : 1. 使能电机 (X)
    DAMP --> OFF : X / 红色 E-STOP
    DAMP --> RESET : 2. 站立复位 (A, 4s 平滑插值)
    RESET --> RUN : 3. 启动推理 (B, 默认官方行走)
    DAMP --> RUN : 躺/趴状态按 B (自动起身 -> 行走)
    RUN --> DAMP : 再次按 B (暂停推理)
    RESET --> OFF : X / 红色 E-STOP
    RUN --> OFF : 红色 E-STOP / CAN 离线保护
```

---

## 运控模型与动作清单

完整运控位于 [`rdk/supermimic_deploy/`](./rdk/supermimic_deploy/)（架构细节与 MuJoCo `sim2sim` 验收见 [rdk/supermimic_deploy/README.md](./rdk/supermimic_deploy/README.md)）。

### 策略模型（`rdk/supermimic_deploy/policies/`）

| 模型文件 | 大小 | 用途 | 关键参数 / 说明 |
| --- | --- | --- | --- |
| `policy_official_walk.onnx` | 2.2 MB | **默认行走（官方 `roboparty_deploy`）** | 按 `B` 默认直接启动；速度限幅 `vx ∈ [-0.4, 0.6]`、`vy ∈ [-0.4, 0.4]`、`wz ∈ [-0.8, 0.8]` |
| `walk.onnx` | 2.2 MB | SuperMimic 备用行走 | 官方模型缺失时自动兜底 |
| `tracker.onnx` | 31 MB | **统一运动追踪（SuperMimic）** | 驱动 3 支舞蹈、仰卧/俯卧人形起身与站立保持 |
| `getup.onnx` | 1.4 MB | v3 PPO 站立/起身 | 直立上电稳态保持与可选硬地兜底（`--fallback v3`） |
| `flip.onnx` | 31 MB | 后空翻策略 | 仅保留兼容启动校验；**服务端与 App 双端已禁用触发** |

### 动作轨迹与建议场地（`rdk/supermimic_deploy/motions/`）

| App 按钮 | 参考动作文件 | 时长 | 最大实测位移半径 | 运动特征 | 建议净空场地 |
| --- | --- | --- | --- | --- | --- |
| **舞蹈 1 · 胜利舞** | `victory_dance_macarena_change_direction_R_001__A321.npz` | 16.8 s | ~0.09 m | 原地 ~90° 转身，最稳 | ≥ 1.5 m × 1.5 m |
| **舞蹈 2 · 街舞** | `dance_hiphop_hip_hop_iv_R_001__A320.npz` | 15.5 s | ~0.49 m（左前） | 含 360° 旋转 | ≥ 2.0 m × 2.0 m |
| **舞蹈 3 · 拉丁舞** | `dance_latino_jive_sequence_R_002__A312.npz` | 23.8 s | ~0.94 m（右前） | >360° 旋转、46° 前倾与跳步 | ≥ 2.5 m × 2.5 m |
| **站立 / 起身** | `getup_back.npz` / `getup_front.npz` | ~10 s | 原地 | 按 IMU 自动判别仰卧/俯卧，不翻身直接撑起 | 周围 ≥ 1.2 m 无障碍 |

---

## 快速部署

> **前置条件**：RDK X5 已具备出厂 `ROS 2 Humble` 及 `roboparty_deploy`（提供 `robot_py` 硬件驱动、`robot.yaml` 与 `create_ap` 工具）。  
> 完整一步步实机部署、AP 加固服务配置与自启验证命令请直接阅读 **[DEPLOY_GUIDE.md](./DEPLOY_GUIDE.md)**。

### 1. 部署运控、桥接与守护脚本到 RDK X5

```bash
# 1) 拷贝完整走路/跳舞/起身运控包到 RDK X5
ssh sunrise@192.168.127.10 'mkdir -p /home/sunrise/supermimic_rpo/deploy_rpo'
scp -r rdk/supermimic_deploy/* sunrise@192.168.127.10:/home/sunrise/supermimic_rpo/deploy_rpo/

# 2) 拷贝 Wi-Fi 桥接服务、开机自启与模式切换脚本
scp rdk/bridge/wifi_joy_bridge.py rdk/scripts/*.sh sunrise@192.168.127.10:/home/sunrise/roboparty/
ssh sunrise@192.168.127.10 'chmod +x /home/sunrise/roboparty/wifi_joy_bridge.py /home/sunrise/roboparty/*.sh'
```

### 2. 配置 5 GHz AP 热点（开机自启）

```bash
# 拷贝 AP 服务与三档配置到 RDK X5 后安装启用
scp rdk/ap/* sunrise@192.168.127.10:/tmp/
ssh sunrise@192.168.127.10 '
  sudo install -Dm755 /home/sunrise/roboparty/roboparty_deploy/tools/create_ap/create_ap /usr/bin/create_ap
  sudo install -Dm644 /tmp/create_ap.service /etc/systemd/system/create_ap.service
  sudo cp /tmp/create_ap_*.conf /etc/
  sudo cp /etc/create_ap_5g_ht40.conf /etc/create_ap.conf
  sudo systemctl disable dnsmasq.service 2>/dev/null || true
  sudo systemctl daemon-reload && sudo systemctl enable create_ap.service
'
# 在 RDK 上可随时切换网络模式：
# /home/sunrise/roboparty/wifi_mode.sh ap | sta | status
```

### 3. 编译并安装 Android 手机遥控 App

```bash
cd rpo_mobile_controller
flutter pub get
flutter analyze
flutter test
flutter build apk --release

# 通过 ADB 安装到手机（或手动拷贝 APK 安装）
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

---

## 日常使用与安全流程

1. **连接热点**：机器人通电等待约 20 秒，手机连 Wi-Fi **`atom`**（密码 **`jujujuju`**）；若 Android 提示无互联网，务必选择 **「保持连接」**。
2. **连接 App**：打开 App 点击 **「自动扫描局域网」**，或直连 **`192.168.12.1:8765`**。
3. **标准启动顺序**：
   - 可选先点右上角 **「电机检测」** 确认 `23/23` 关节全部在线；
   - 按 **`1. 使能电机 (X)`** → **`2. 站立复位 (A)`**（等待 4 秒站稳）→ **`3. 启动推理 (B)`** 进入官方行走；
   - 推左摇杆前后/横移、右滑杆转向；站稳后长按舞蹈键（0.55 s）触发对应舞蹈；
   - 任意时刻按红色 **`急停失能`** 立即下电。

---

## 仓库目录详情

<details>
<summary>点击展开完整目录树（共 84 个文件）</summary>

```text
.
├── README.md
├── DEPLOY_GUIDE.md                         # 完整实机部署、AP 加固与排查手册
├── docs/
│   ├── images/controller_ui.jpg            # 手机 App 实机运行界面截图
│   └── media/
│       ├── demo.mp4                        # 实机遥控高清演示视频（H.264，28.4 s）
│       └── demo_preview.gif                # README 内联动图预览
├── rpo_mobile_controller/                  # Flutter Android 横屏遥控 App
│   ├── lib/
│   │   ├── main.dart
│   │   ├── models/robot_state.dart         # 遥测、动作模式、电机检测与日志模型
│   │   ├── services/robot_client.dart      # WebSocket 客户端 + UDP 局域网自动发现
│   │   ├── screens/controller_screen.dart  # X->A->B 状态机、双摇杆与动作面板
│   │   └── widgets/                        # 虚拟摇杆、姿态球、长按防误触、电机/日志弹窗
│   ├── android/                            # Android 工程与原生 MulticastLock / Prefs 桥
│   └── test/widget_test.dart               # Flutter Widget 单元测试
└── rdk/                                    # RDK X5 机器人端全套代码与配置
    ├── bridge/
    │   └── wifi_joy_bridge.py              # WebSocket (:8765) + UDP (:8766) <-> ROS 2 桥接
    ├── supermimic_deploy/                  # 完整走路/跳舞/起身运控包
    │   ├── README.md                       # SuperMimic 运控说明与 sim2sim 验收
    │   ├── run_rpo.py                      # 50 Hz 主控循环、安全层与 /rpo_telemetry
    │   ├── rpo_stack.py                    # 核心推理栈（DancePolicy / GetupPolicy / Supervisor）
    │   ├── unified.py                      # 统一运动追踪与摔倒→插值→起身状态机
    │   ├── walk.py                         # 行走策略封装（10 帧历史与平滑起走）
    │   ├── interp_getup.py                 # 起身前关节平滑插值
    │   ├── rpo_joint_params.json           # 23 关节 PD 增益与限位配置
    │   ├── start_show.sh / stop_show.sh    # 后台启停脚本
    │   ├── keypad.py                       # 终端键盘控制
    │   ├── sim2sim.py / sim2sim_tracker.py # CPU MuJoCo 验收脚本
    │   ├── policies/                       # ONNX 模型权重（走路/追踪/起身/后空翻）
    │   └── motions/                        # 3 支舞蹈 + 仰卧/俯卧起身等 9 组 .npz 动作
    ├── scripts/                            # 开机自启、3 路守护与 AP/STA 一键切换
    │   ├── autostart_boot.sh
    │   ├── supermimic_watchdog.sh
    │   ├── wifi_joy_watchdog.sh
    │   ├── joy_watchdog.sh
    │   ├── wifi_mode.sh
    │   └── switch_to_ap.sh
    └── ap/                                 # 加固版 create_ap systemd 服务与三档配置
        ├── create_ap.service
        ├── create_ap_5g_ht40.conf
        ├── create_ap_5g_20m.conf
        └── create_ap_24g.conf
```

</details>

---

## 常见排查

| 现象 | 排查与解决 |
| --- | --- |
| 机器人重启后 App 连不上 `192.168.12.1` | 手机在机器人重启后会断开无外网热点 `atom`，需手动重连 `atom` 并等待 5–8 秒拿到 DHCP IP 后再连接 |
| 连上 App 但看不到跳舞/起身按钮 | 检查 RDK `screen -ls`，确保运行的是 `supermimic_session` 而非官方 `inference_session` |
| 按 `A` 复位提示「关节读数超范围」 | 先按 `X` 泄力，将日志提示的超限关节手动回正到机械零位附近后重新 `X → A` |
| 需要临时让 RDK 联网安装依赖 | 插有线网线到 `eth0`，或执行 `/home/sunrise/roboparty/wifi_mode.sh sta` 切回普通 Wi-Fi，用完再切回 `ap` |

> **安全提示**：首次上机或更换地面材质测试时，请务必配合吊装保护带并在舞蹈动作净空范围内操作，随时准备触发软件 **E-STOP** 或机身硬件急停开关。
