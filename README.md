# RoboParty RPO Mobile Controller, Locomotion Stack & RDK X5 Bridge

RoboParty RPO（23-DoF 人形机器人）的一体化实机部署仓库，包含：
- **Android Flutter 横屏手机遥控 App**（双虚拟摇杆、姿态球、23 关节电机检测、实时日志、UDP 自动发现）
- **完整的走路 / 跳舞 / 躺趴自动起身实机运控代码、ONNX 策略模型与动作轨迹**（官方行走策略 + SuperMimic 统一追踪器）
- **RDK X5 端 Wi-Fi/ROS 2 桥接服务、开机自启守护脚本与 5 GHz 独立 AP 热点套件**

---

## 实机遥控演示

[![RoboParty RPO 手机遥控实机演示（点击查看高清原视频）](./docs/media/demo_preview.gif)](./docs/media/demo.mp4)

> 完整高清原视频（960×540 · 30 fps · H.264 含声音 · 28.4 s）：[点击查看 / 下载 `docs/media/demo.mp4`](./docs/media/demo.mp4)

## 手机遥控界面预览

![RoboParty RPO 手机遥控界面](./docs/images/controller_ui.jpg)

---

## 仓库结构

```text
.
├── README.md
├── DEPLOY_GUIDE.md                         # 完整实机部署、5 GHz AP 配置与故障排查教程
├── docs/
│   ├── images/controller_ui.jpg            # 手机遥控 App 实机运行界面截图
│   └── media/
│       ├── demo.mp4                        # 实机遥控高清演示视频（H.264，28.4 s）
│       └── demo_preview.gif                # README 内联动图预览
├── rpo_mobile_controller/                  # Flutter Android 横屏遥控 App
│   ├── lib/
│   │   ├── models/robot_state.dart         # 遥测、动作模式、电机检测与日志数据模型
│   │   ├── services/robot_client.dart      # WebSocket 客户端 + UDP 局域网自动发现（默认 192.168.12.1:8765）
│   │   ├── screens/controller_screen.dart  # X->A->B 状态机、双摇杆与动作面板
│   │   └── widgets/                        # 虚拟摇杆、姿态球、长按防误触按钮、电机/日志弹窗
│   ├── android/                            # Android 工程与原生 SharedPreferences / MulticastLock 桥
│   └── test/                               # Flutter Widget 单元测试
└── rdk/                                    # RDK X5 机器人端全套运控、桥接与 AP 部署文件
    ├── bridge/
    │   └── wifi_joy_bridge.py              # WebSocket (:8765) + UDP (:8766) <-> ROS 2 /joy & /rpo_telemetry
    ├── supermimic_deploy/                  # 完整走路 / 跳舞 / 躺趴起身实机运控包（可直接拷到 RDK 运行）
    │   ├── README.md                       # SuperMimic 运控原理、sim2sim 验收与按键说明
    │   ├── run_rpo.py                      # 50 Hz 真机/仿真主控、X->A->B 状态机、/joy 源分离仲裁、CAN 离线保护
    │   ├── rpo_stack.py                    # 核心推理栈（观测历史、ONNX 推理、DancePolicy / GetupPolicy / Supervisor）
    │   ├── unified.py                      # SuperMimic 统一运动追踪与摔倒→插值→起身状态机
    │   ├── walk.py                         # 行走策略封装（10 帧历史拼接、对齐官方 default.yaml 限幅与平滑起走）
    │   ├── interp_getup.py                 # 起身前关节平滑插值模块
    │   ├── rpo_joint_params.json           # 23 关节顺序、PD 增益（kp/kd）、动作缩放与机械限位
    │   ├── start_show.sh / stop_show.sh    # 后台启停脚本（默认加载官方行走模型 policy_official_walk.onnx）
    │   ├── keypad.py                       # 终端键盘调试遥控
    │   ├── sim2sim.py / sim2sim_tracker.py # CPU MuJoCo 域随机化验收脚本
    │   ├── policies/                       # ONNX 策略权重（走路 / 跳舞追踪 / 起身 / 兜底 / 后空翻）
    │   └── motions/                        # 参考动作轨迹 .npz（3 支舞蹈 / 仰卧起身 / 俯卧起身 / 站姿等）
    ├── scripts/                            # 开机自启、守护与 AP/STA 一键切换脚本
    │   ├── autostart_boot.sh
    │   ├── supermimic_watchdog.sh
    │   ├── wifi_joy_watchdog.sh
    │   ├── joy_watchdog.sh
    │   ├── wifi_mode.sh
    │   └── switch_to_ap.sh
    └── ap/                                 # 加固版 5 GHz / 2.4 GHz create_ap systemd 服务与三档配置
        ├── create_ap.service
        ├── create_ap_5g_ht40.conf
        ├── create_ap_5g_20m.conf
        └── create_ap_24g.conf
```

---

## 走路、跳舞与起身运控清单

完整运控位于 `rdk/supermimic_deploy/`（详见 [rdk/supermimic_deploy/README.md](./rdk/supermimic_deploy/README.md)），采用 **官方行走模型 + SuperMimic 统一动作追踪器** 融合架构：

### 策略模型（`rdk/supermimic_deploy/policies/`）
| 模型文件 | 用途 | 说明 |
| --- | --- | --- |
| `policy_official_walk.onnx` | **默认行走策略（官方 `roboparty_deploy`）** | 按 `B` 进入推理后默认直接启动；速度限幅 `vx ∈ [-0.4, 0.6]`、`vy ∈ [-0.4, 0.4]`、`wz ∈ [-0.8, 0.8]` |
| `walk.onnx` | SuperMimic 备用行走策略 | 当官方模型不可用时自动兜底 |
| `tracker.onnx` | **统一运动追踪策略（SuperMimic）** | 负责 3 支舞蹈、仰卧/俯卧人形起身与站立保持 |
| `getup.onnx` | v3 PPO 站立/起身策略 | 用于直立上电保持与可选硬地兜底（`--fallback v3`） |
| `flip.onnx` | 后空翻策略权重 | 仅保留文件以兼容启动脚本校验；**服务端与 App 双端已硬拦截禁用触发** |

### 动作轨迹与实测安全空间（`rdk/supermimic_deploy/motions/`）
| App 按钮 | 动作文件 | 时长 | 最大实测位移半径 | 建议净空场地 |
| --- | --- | --- | --- | --- |
| **舞蹈 1 · 胜利舞** | `victory_dance_macarena_change_direction_R_001__A321.npz` | 16.8 s | ~0.09 m（原地 ~90° 转身） | ≥ 1.5 m × 1.5 m |
| **舞蹈 2 · 街舞** | `dance_hiphop_hip_hop_iv_R_001__A320.npz` | 15.5 s | ~0.49 m（左前，含 360° 旋转） | ≥ 2.0 m × 2.0 m |
| **舞蹈 3 · 拉丁舞** | `dance_latino_jive_sequence_R_002__A312.npz` | 23.8 s | ~0.94 m（右前，>360° 旋转与跳步） | ≥ 2.5 m × 2.5 m |
| **站立 / 躺趴起身** | `getup_back.npz`（仰卧）/ `getup_front.npz`（俯卧） | ~10 s | 原地不翻身直接撑起 | 周围 ≥ 1.2 m 无障碍 |

---

## 核心功能与安全机制

- **`X → A → B` 标准上电流程**：开机默认安全 `OFF`（电机泄力，IMU 持续上报）→ `X` 使能阻尼 → `A` 4 秒平滑站立复位 → `B` 启动官方行走（若处于躺/趴姿态则自动起身后再切入行走）；红色 `E-STOP` 严格幂等下电。
- **物理 Xbox 手柄与手机无缝共存**：`run_rpo.py` 对 `/joy` 按来源分离仲裁，物理手柄静止时的 20 Hz 零帧不会覆盖手机摇杆；手机断连或超时 0.90 s 自动清零速度。
- **硬件异常保护**：CAN 总线瞬断或单电机离线自动安全回落 `OFF` 并通过遥测告警，避免主控崩溃；23 关节复位前自动做关节范围安全校验。
- **实时遥测与运维**：10 Hz IMU 姿态球、23 关节电机在线检测、实时日志查看、UDP 一键局域网扫描。
- **5 GHz 独立 AP 热点**：RDK 开机自启热点 `atom`（5 GHz 信道 149，网关 `192.168.12.1`），规避 2.4 GHz 与 USB 3.0 干扰，实测 0% 丢包、低至 3.5 ms 延迟，并支持与有线网口（`192.168.127.10`）并行调试。

---

## 快速开始

完整 RDK X5 部署、5 GHz AP 配置与故障排查请直接参阅 **[DEPLOY_GUIDE.md](./DEPLOY_GUIDE.md)**。

### 1. 部署运控与桥接到 RDK X5
```bash
# 1) 拷贝完整运控包到 RDK X5
scp -r rdk/supermimic_deploy/* sunrise@192.168.127.10:/home/sunrise/supermimic_rpo/deploy_rpo/

# 2) 拷贝 Wi-Fi 桥接与守护/开机脚本
scp rdk/bridge/wifi_joy_bridge.py rdk/scripts/*.sh sunrise@192.168.127.10:/home/sunrise/roboparty/
```
更多开机自启与 5 GHz AP 安装步骤见 [DEPLOY_GUIDE.md](./DEPLOY_GUIDE.md)。

### 2. 编译安装 Android 遥控 App
```bash
cd rpo_mobile_controller
flutter pub get
flutter analyze
flutter test
flutter build apk --release
# 安装到手机：adb install -r build/app/outputs/flutter-apk/app-release.apk
```
