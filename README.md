# RoboParty RPO Mobile Controller & RDK X5 Bridge

RoboParty RPO（23-DoF 人形机器人）的 **Android Flutter 手机遥控器** 及 **RDK X5 端 Wi-Fi/ROS 2 桥接、SuperMimic 控制集成与 5 GHz AP 热点部署套件**。

## 实机遥控演示

[![RoboParty RPO 手机遥控实机演示（点击查看高清原视频）](./docs/media/demo_preview.gif)](./docs/media/demo.mp4)

> 完整高清原视频（960×540 · 30 fps · H.264 含声音 · 28.4 s）：[点击查看 / 下载 `docs/media/demo.mp4`](./docs/media/demo.mp4)

## 手机遥控界面预览

![RoboParty RPO 手机遥控界面](./docs/images/controller_ui.jpg)

## 仓库结构

```text
.
├── README.md
├── DEPLOY_GUIDE.md                   # 完整实机部署、5 GHz AP 配置与排查教程
├── docs/
│   ├── images/controller_ui.jpg      # 手机遥控 App 实机界面截图
│   └── media/
│       ├── demo.mp4                  # 实机遥控高清演示视频（H.264，28.4 s）
│       └── demo_preview.gif          # README 内联动图预览
├── rpo_mobile_controller/            # Flutter Android 横屏遥控 App
│   ├── lib/
│   │   ├── models/robot_state.dart   # 遥测、动作模式、电机检测与日志数据模型
│   │   ├── services/robot_client.dart# WebSocket 客户端 + UDP 局域网自动发现
│   │   ├── screens/controller_screen.dart # X->A->B 状态机与双摇杆/动作面板
│   │   └── widgets/                  # 虚拟摇杆、姿态球、长按防误触按钮、电机/日志弹窗
│   ├── android/                      # Android 工程与原生 SharedPreferences / MulticastLock 桥
│   └── test/                         # Flutter Widget 单元测试
└── rdk/                              # RDK X5 机器人端部署代码与配置
    ├── bridge/
    │   └── wifi_joy_bridge.py        # WebSocket (:8765) + UDP (:8766) <-> ROS 2 /joy & /rpo_telemetry
    ├── supermimic_deploy/            # 适配手机 App 与官方行走模型的 supermimic_rpo/deploy_rpo 脚本
    │   ├── run_rpo.py                # X->A->B 状态机、物理手柄/手机 /joy 源分离仲裁、CAN 离线保护、后空翻拦截
    │   ├── walk.py                   # 对齐官方 default.yaml 速度限制与平滑起走
    │   └── start_show.sh             # 手动启动脚本（默认加载官方 policy.onnx 行走模型）
    ├── scripts/                      # 开机自启、守护与 AP/STA 切换脚本
    │   ├── autostart_boot.sh
    │   ├── supermimic_watchdog.sh
    │   ├── wifi_joy_watchdog.sh
    │   ├── wifi_mode.sh
    │   └── switch_to_ap.sh
    └── ap/                           # 5 GHz / 2.4 GHz create_ap systemd 服务与三档配置
        ├── create_ap.service
        ├── create_ap_5g_ht40.conf
        ├── create_ap_5g_20m.conf
        └── create_ap_24g.conf
```

## 主要功能

- **双虚拟摇杆 + `X → A → B` 安全控制流**：开机安全 `OFF` → `X` 使能阻尼 → `A` 4 秒平滑站立复位 → `B` 启动官方行走模型（`policy.onnx`），红色 `E-STOP` 严格幂等下电。
- **动态动作扩展**：支持站立/躺趴自动起身（`getup_back` / `getup_front`）与 3 支舞蹈（长按 0.55 s 防误触），后空翻在服务端与 App 双端安全禁用。
- **与物理 Xbox 手柄共存**：`/joy` 按来源仲裁，物理手柄静止零帧不会覆盖手机摇杆；手机断连或超时 0.90 s 自动清零速度。
- **实时遥测与运维**：10 Hz IMU 姿态球、23 关节电机在线检测、实时日志查看、UDP 一键局域网扫描发现。
- **独立 5 GHz AP 热点**：开机自启 `atom`（5 GHz 信道 149，网关 `192.168.12.1`），规避 2.4 GHz 干扰，实测 0% 丢包、低至 3.5 ms 延迟。

## 快速开始

详细安装、RDK 部署与安全操作步骤请参阅 **[DEPLOY_GUIDE.md](./DEPLOY_GUIDE.md)**。

### 编译 Android APK
```bash
cd rpo_mobile_controller
flutter pub get
flutter test
flutter build apk --release
```
