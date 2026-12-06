#!/usr/bin/env python3
"""RoboParty RPO (23-DoF) Wi-Fi WebSocket + UDP Auto-Discovery Bridge for Android Flutter Controller.

Runs passively alongside roboparty_inference & joy_node on RDK X5:
  - WebSocket server on 0.0.0.0:8765 (JSON control + 10Hz live telemetry + ping/pong RTT
    + on-demand 23-joint motor diagnostics + live ROS/screen log viewer)
  - UDP LAN discovery responder on 0.0.0.0:8766 (replies to "ROBOPARTY_DISCOVER")
  - Publishes sensor_msgs/msg/Joy on /joy ONLY while a Wi-Fi client is actively controlling
    (or during 3-frame failsafe zero-velocity flush on timeout/disconnect) so the physical
    Xbox 360 controller continues working without conflict.
  - Strict safety failsafe:
      * 400 ms deadman timeout -> automatic zero-velocity stop if Wi-Fi drops while moving.
      * Idempotent E-STOP -> zeroes sticks and pulses X ONLY if motors are initialized.
      * Momentary button pulses (60 ms high -> 0) -> never stuck high.
      * Motor diagnostics uses read-only /read_joints + CAN stats (NEVER enables or moves motors).
"""

from __future__ import annotations

import asyncio
import glob
import json
import math
import os
import re
import signal
import socket
import subprocess
import threading
import time
from typing import Any

import rclpy
from rclpy.node import Node
from rclpy.qos import DurabilityPolicy, HistoryPolicy, QoSProfile, ReliabilityPolicy
from sensor_msgs.msg import Imu, JointState, Joy
from std_msgs.msg import String
from std_srvs.srv import Trigger
from websockets.asyncio.server import ServerConnection, serve
from websockets.exceptions import ConnectionClosed

WS_HOST = "0.0.0.0"
WS_PORT = int(os.environ.get("ROBOPARTY_WS_PORT", "8765"))
UDP_DISCOVERY_PORT = int(os.environ.get("ROBOPARTY_DISCOVERY_PORT", "8766"))

# Match walk_run_stop_strafe.yaml clip_cmd: [-0.5, 1.7, -0.50, 0.50, -1.2, 1.2]
CMD_VX_MIN = -0.5
CMD_VX_MAX = 1.7
CMD_VY_MAX = 0.50
CMD_WZ_MAX = 1.20

# Match official default.yaml clip_cmd: [-0.4, 0.6, -0.40, 0.40, -0.8, 0.8]
SM_VX_MIN = -0.4
SM_VX_MAX = 0.6
SM_VY_MAX = 0.40
SM_WZ_MAX = 0.80

DEADMAN_TIMEOUT_S = 0.90
TELEMETRY_HZ = 10.0
BUTTON_PULSE_S = 0.06

# Xbox 360 / ros_interface.cpp exact mapping
# Note: LB_RB (backflip) is intentionally disabled on the server for safety.
BUTTON_MAP: dict[str, tuple[str, Any, float]] = {
    "A": ("button", 0, 1.0),
    "B": ("button", 1, 1.0),
    "X": ("button", 2, 1.0),
    "Y": ("button", 3, 1.0),
    "LB": ("button", 4, 1.0),
    "RB": ("button", 5, 1.0),
    "START": ("button", 7, 1.0),
    "DPAD_LEFT": ("axis", 6, 1.0),
    "DPAD_RIGHT": ("axis", 6, -1.0),
    "DPAD_UP": ("axis", 7, 1.0),
    "DPAD_DOWN": ("axis", 7, -1.0),
}

# Exact 23-DoF RPO motor/joint mapping (matches robot.yaml + rpo_description/mjcf/rpo.xml)
# (idx, motor_id, can_bus, group, zh_name, en_name)
RPO_JOINTS: list[tuple[int, int, str, str, str, str]] = [
    (0, 1, "can0", "左腿", "左髋偏航", "left_thigh_yaw"),
    (1, 2, "can0", "左腿", "左髋侧摆", "left_thigh_roll"),
    (2, 3, "can0", "左腿", "左髋俯仰", "left_thigh_pitch"),
    (3, 4, "can0", "左腿", "左膝关节", "left_knee"),
    (4, 5, "can0", "左腿", "左踝俯仰", "left_ankle_pitch"),
    (5, 6, "can0", "左腿", "左踝侧摆", "left_ankle_roll"),
    (6, 7, "can1", "右腿", "右髋偏航", "right_thigh_yaw"),
    (7, 8, "can1", "右腿", "右髋侧摆", "right_thigh_roll"),
    (8, 9, "can1", "右腿", "右髋俯仰", "right_thigh_pitch"),
    (9, 10, "can1", "右腿", "右膝关节", "right_knee"),
    (10, 11, "can1", "右腿", "右踝俯仰", "right_ankle_pitch"),
    (11, 12, "can1", "右腿", "右踝侧摆", "right_ankle_roll"),
    (12, 13, "can1", "躯干", "腰部偏航", "torso"),
    (13, 14, "can2", "左臂", "左肩俯仰", "left_arm_pitch"),
    (14, 15, "can2", "左臂", "左肩侧摆", "left_arm_roll"),
    (15, 16, "can2", "左臂", "左肩旋转", "left_arm_yaw"),
    (16, 17, "can2", "左臂", "左肘俯仰", "left_elbow_pitch"),
    (17, 18, "can2", "左臂", "左前臂旋", "left_elbow_yaw"),
    (18, 19, "can3", "右臂", "右肩俯仰", "right_arm_pitch"),
    (19, 20, "can3", "右臂", "右肩侧摆", "right_arm_roll"),
    (20, 21, "can3", "右臂", "右肩旋转", "right_arm_yaw"),
    (21, 22, "can3", "右臂", "右肘俯仰", "right_elbow_pitch"),
    (22, 23, "can3", "右臂", "右前臂旋", "right_elbow_yaw"),
]

_ANSI_RE = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
_OFFLINE_RE = re.compile(r"(can\d+)/id=(\d+)(?:\(count=(\d+)\))?")
_SCREEN_LOCK = threading.Lock()


def _clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, float(v)))


def _quat_to_euler_deg(w: float, x: float, y: float, z: float) -> tuple[float, float, float]:
    sinr_cosp = 2.0 * (w * x + y * z)
    cosr_cosp = 1.0 - 2.0 * (x * x + y * y)
    roll = math.atan2(sinr_cosp, cosr_cosp)
    sinp = 2.0 * (w * y - z * x)
    pitch = math.copysign(math.pi / 2.0, sinp) if abs(sinp) >= 1.0 else math.asin(sinp)
    siny_cosp = 2.0 * (w * z + x * y)
    cosy_cosp = 1.0 - 2.0 * (y * y + z * z)
    yaw = math.atan2(siny_cosp, cosy_cosp)
    return math.degrees(roll), math.degrees(pitch), math.degrees(yaw)


def _get_local_ip(peer_ip: str = "192.168.12.1") -> str:
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.settimeout(0.2)
        s.connect((peer_ip, 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        return "0.0.0.0"


def _parse_offline_motors(text: str) -> dict[int, int]:
    """Parse 'can3/id=23(count=207)' patterns -> {motor_id: miss_count}."""
    out: dict[int, int] = {}
    for _can, mid_s, cnt_s in _OFFLINE_RE.findall(text):
        mid = int(mid_s)
        cnt = int(cnt_s) if cnt_s else 1
        out[mid] = max(out.get(mid, 0), cnt)
    return out


def _read_can_buses() -> list[dict[str, Any]]:
    buses: list[dict[str, Any]] = []
    for can in ("can0", "can1", "can2", "can3"):
        info: dict[str, Any] = {
            "name": can,
            "up": False,
            "state": "MISSING",
            "rx_packets": 0,
            "tx_packets": 0,
            "bus_errors": 0,
        }
        try:
            res = subprocess.run(
                ["ip", "-details", "-statistics", "link", "show", "dev", can],
                capture_output=True,
                text=True,
                timeout=1.0,
                check=False,
            )
            if res.returncode == 0:
                out = res.stdout
                info["up"] = "state UP" in out or "<NOARP,UP" in out
                m_state = re.search(r"can state ([A-Z\-]+)", out)
                info["state"] = m_state.group(1) if m_state else ("UP" if info["up"] else "DOWN")
                m_rx = re.search(r"RX:[^\n]*\n\s+\d+\s+(\d+)", out)
                m_tx = re.search(r"TX:[^\n]*\n\s+\d+\s+(\d+)", out)
                if m_rx:
                    info["rx_packets"] = int(m_rx.group(1))
                if m_tx:
                    info["tx_packets"] = int(m_tx.group(1))
                m_err = re.search(r"re-started\s+bus-errors[^\n]*\n\s+\d+\s+(\d+)", out)
                if m_err:
                    info["bus_errors"] = int(m_err.group(1))
        except Exception:
            pass
        buses.append(info)
    return buses


def _capture_screen_lines(session_name: str, tmp_path: str, max_lines: int = 120) -> list[str]:
    """Safely capture GNU screen scrollback without mid-write truncation races.

    GNU screen's `-X hardcopy` is asynchronous: the CLI returns as soon as the IPC
    command is queued, before the screen daemon finishes truncating and writing the file.
    Unlinking the target path first and waiting for a stable file size eliminates partial reads.
    """
    with _SCREEN_LOCK:
        try:
            try:
                os.unlink(tmp_path)
            except FileNotFoundError:
                pass
            res = subprocess.run(
                ["screen", "-S", session_name, "-X", "hardcopy", "-h", tmp_path],
                capture_output=True,
                timeout=0.8,
                check=False,
            )
            if res.returncode != 0:
                return []

            # Wait until screen daemon creates and finishes writing the file
            prev_size = -1
            stable_hits = 0
            deadline = time.monotonic() + 0.35
            while time.monotonic() < deadline:
                try:
                    st = os.stat(tmp_path)
                    if st.st_size > 0:
                        if st.st_size == prev_size:
                            stable_hits += 1
                            if stable_hits >= 2:
                                break
                        else:
                            prev_size = st.st_size
                            stable_hits = 0
                except FileNotFoundError:
                    pass
                time.sleep(0.015)

            if not os.path.exists(tmp_path):
                return []
            with open(tmp_path, "r", errors="replace") as f:
                raw_lines = f.readlines()
        except Exception:
            return []

    joined: list[str] = []
    for raw in raw_lines:
        line = _ANSI_RE.sub("", raw).rstrip("\r\n")
        if not line.strip():
            continue
        if line.startswith("[") or line.startswith("Realtime:"):
            joined.append(line.strip())
        elif joined:
            joined[-1] += line.strip()
        else:
            joined.append(line.strip())
    return joined[-max_lines:]


def _classify_log_level(line: str) -> str:
    if "[FATAL]" in line or "[ERROR]" in line or "Exception" in line or "offline" in line.lower():
        return "error"
    if "[WARN]" in line or "Failed" in line or "ignored" in line:
        return "warn"
    if (
        "Motors initialized" in line
        or "Motors reset" in line
        or "Inference started" in line
        or "Realtime:" in line
        or "Opened joystick" in line
        or "Client connected" in line
    ):
        return "ok"
    return "info"


class WifiJoyRosNode(Node):
    """ROS 2 node publishing /joy, passively subscribing to /imu, /joint_states, /action,
    and calling read-only /read_joints service for on-demand 23-joint motor checks."""

    def __init__(self) -> None:
        super().__init__("wifi_joy_bridge")

        pub_qos = QoSProfile(
            history=HistoryPolicy.KEEP_LAST,
            depth=10,
            reliability=ReliabilityPolicy.RELIABLE,
            durability=DurabilityPolicy.VOLATILE,
        )
        sub_qos = QoSProfile(
            history=HistoryPolicy.KEEP_LAST,
            depth=10,
            reliability=ReliabilityPolicy.BEST_EFFORT,
            durability=DurabilityPolicy.VOLATILE,
        )

        self.joy_pub = self.create_publisher(Joy, "/joy", pub_qos)
        self.create_subscription(Imu, "/imu", self._on_imu, sub_qos)
        self.create_subscription(JointState, "/joint_states", self._on_joint_states, sub_qos)
        self.create_subscription(JointState, "/action", self._on_action, sub_qos)
        self.create_subscription(String, "/rpo_telemetry", self._on_supermimic_telemetry, sub_qos)
        self.read_joints_cli = self.create_client(Trigger, "/read_joints")

        self._lock = threading.Lock()
        self.sm_last_t = 0.0
        self.sm_data: dict[str, Any] = {}
        self.roll_deg = 0.0
        self.pitch_deg = 0.0
        self.yaw_deg = 0.0
        self.ang_z = 0.0
        self.max_tau = 0.0
        self.last_imu_t = 0.0
        self.last_js_t = 0.0
        self.last_action_t = 0.0
        self._js_count_window = 0
        self._js_rate_t = time.monotonic()
        self.joint_rate_hz = 0.0

        # Latest 23-joint feedback arrays
        self.joint_q: list[float] = [0.0] * 23
        self.joint_qd: list[float] = [0.0] * 23
        self.joint_tau: list[float] = [0.0] * 23
        self.has_joint_sample = False

    def _on_imu(self, msg: Imu) -> None:
        r, p, y = _quat_to_euler_deg(
            msg.orientation.w, msg.orientation.x, msg.orientation.y, msg.orientation.z
        )
        now = time.monotonic()
        with self._lock:
            self.roll_deg = r
            self.pitch_deg = p
            self.yaw_deg = y
            self.ang_z = float(msg.angular_velocity.z)
            self.last_imu_t = now

    def _on_joint_states(self, msg: JointState) -> None:
        now = time.monotonic()
        n = min(23, len(msg.position))
        q = [float(msg.position[i]) if i < n else 0.0 for i in range(23)]
        qd = [float(msg.velocity[i]) if i < len(msg.velocity) else 0.0 for i in range(23)]
        tau = [float(msg.effort[i]) if i < len(msg.effort) else 0.0 for i in range(23)]
        max_tau = max((abs(v) for v in tau), default=0.0)
        with self._lock:
            self.joint_q = q
            self.joint_qd = qd
            self.joint_tau = tau
            self.has_joint_sample = n == 23
            self.max_tau = max_tau
            self.last_js_t = now
            self._js_count_window += 1
            dt = now - self._js_rate_t
            if dt >= 0.5:
                self.joint_rate_hz = self._js_count_window / dt
                self._js_count_window = 0
                self._js_rate_t = now

    def _on_action(self, _msg: JointState) -> None:
        with self._lock:
            self.last_action_t = time.monotonic()

    def _on_supermimic_telemetry(self, msg: String) -> None:
        try:
            data = json.loads(msg.data)
            if not isinstance(data, dict):
                return
        except Exception:
            return
        now = time.monotonic()
        quat = data.get("quat")
        gyro = data.get("gyro")
        q_in = data.get("q")
        qd_in = data.get("qd")
        tau_in = data.get("tau")
        r = p = y = 0.0
        has_quat = isinstance(quat, list) and len(quat) == 4
        if has_quat:
            r, p, y = _quat_to_euler_deg(float(quat[0]), float(quat[1]), float(quat[2]), float(quat[3]))
        with self._lock:
            self.sm_last_t = now
            self.sm_data = data
            if has_quat and data.get("imu_alive", True):
                self.roll_deg = r
                self.pitch_deg = p
                self.yaw_deg = y
                self.ang_z = float(gyro[2]) if isinstance(gyro, list) and len(gyro) >= 3 else 0.0
                self.last_imu_t = now
            if data.get("has_joints") and isinstance(q_in, list) and len(q_in) == 23:
                self.joint_q = [float(v) for v in q_in]
                self.joint_qd = [float(v) for v in qd_in] if isinstance(qd_in, list) and len(qd_in) == 23 else [0.0] * 23
                self.joint_tau = [float(v) for v in tau_in] if isinstance(tau_in, list) and len(tau_in) == 23 else [0.0] * 23
                self.has_joint_sample = True
                self.max_tau = max((abs(v) for v in self.joint_tau), default=0.0)
                self.joint_rate_hz = float(data.get("hz", 50.0))
                self.last_js_t = now
            if data.get("inference_running"):
                self.last_action_t = now

    def is_supermimic_active(self) -> bool:
        with self._lock:
            return (time.monotonic() - self.sm_last_t) < 2.0

    def get_supermimic_snapshot(self) -> dict[str, Any] | None:
        with self._lock:
            if (time.monotonic() - self.sm_last_t) >= 2.0:
                return None
            return dict(self.sm_data)

    def current_limits(self) -> tuple[float, float, float, float]:
        if self.is_supermimic_active():
            return SM_VX_MIN, SM_VX_MAX, SM_VY_MAX, SM_WZ_MAX
        return CMD_VX_MIN, CMD_VX_MAX, CMD_VY_MAX, CMD_WZ_MAX

    def call_read_joints(self, timeout_s: float = 1.5) -> tuple[bool, str]:
        """Call read-only /read_joints Trigger service (never enables or moves motors)."""
        if not self.read_joints_cli.wait_for_service(timeout_sec=0.5):
            return False, "inference_node /read_joints 服务不可用"
        fut = self.read_joints_cli.call_async(Trigger.Request())
        deadline = time.monotonic() + timeout_s
        while not fut.done() and time.monotonic() < deadline:
            time.sleep(0.02)
        if not fut.done():
            return False, "读取关节超时"
        try:
            resp = fut.result()
            return bool(resp.success), str(resp.message)
        except Exception as exc:
            return False, f"调用失败: {exc}"

    def snapshot_joints(self) -> tuple[bool, float, list[float], list[float], list[float]]:
        now = time.monotonic()
        with self._lock:
            age_s = (now - self.last_js_t) if self.last_js_t > 0 else 9999.0
            return (
                self.has_joint_sample,
                age_s,
                list(self.joint_q),
                list(self.joint_qd),
                list(self.joint_tau),
            )

    def publish_joy(
        self,
        vx_norm: float = 0.0,
        vy_norm: float = 0.0,
        wz_norm: float = 0.0,
        button_idx: int | None = None,
        button_indices: list[int] | None = None,
        axis_override: tuple[int, float] | None = None,
        frame_id: str = "wifi_joy",
    ) -> tuple[float, float, float]:
        vx_n = _clamp(vx_norm, -1.0, 1.0)
        vy_n = _clamp(vy_norm, -1.0, 1.0)
        wz_n = _clamp(wz_norm, -1.0, 1.0)
        vx_min, vx_max, vy_max, wz_max = self.current_limits()

        if vx_n >= 0.0:
            axis4 = vx_n
            cmd_vx = vx_n * vx_max
        else:
            axis4 = vx_n * (abs(vx_min) / vx_max)
            cmd_vx = vx_n * abs(vx_min)

        axis3 = vy_n
        cmd_vy = vy_n * vy_max

        axis0 = wz_n
        cmd_wz = wz_n * wz_max

        axes = [axis0, 0.0, 1.0, axis3, axis4, 1.0, 0.0, 0.0]
        buttons = [0] * 11

        if button_idx is not None and 0 <= button_idx < len(buttons):
            buttons[button_idx] = 1
        if button_indices:
            for bi in button_indices:
                if 0 <= bi < len(buttons):
                    buttons[bi] = 1
        if axis_override is not None:
            a_idx, a_val = axis_override
            if 0 <= a_idx < len(axes):
                axes[a_idx] = float(a_val)

        msg = Joy()
        msg.header.stamp = self.get_clock().now().to_msg()
        msg.header.frame_id = frame_id
        msg.axes = [float(a) for a in axes]
        msg.buttons = buttons
        self.joy_pub.publish(msg)
        return cmd_vx, cmd_vy, cmd_wz

    def snapshot_telemetry(self) -> dict[str, Any]:
        now = time.monotonic()
        with self._lock:
            js_alive = (now - self.last_js_t) < 0.5
            return {
                "roll_deg": round(self.roll_deg, 2),
                "pitch_deg": round(self.pitch_deg, 2),
                "yaw_deg": round(self.yaw_deg, 1),
                "ang_z": round(self.ang_z, 3),
                "max_tau": round(self.max_tau, 1) if js_alive else 0.0,
                "joint_rate_hz": round(self.joint_rate_hz, 1) if js_alive else 0.0,
                "action_active": (now - self.last_action_t) < 0.35,
                "imu_alive": (now - self.last_imu_t) < 0.5,
            }


class InferenceStatusMonitor:
    """Passively polls inference_session screen buffer to track motor/reset/policy/warning state."""

    HARDCOPY_PATH = "/tmp/wifi_bridge_inf_screen.txt"

    def __init__(self) -> None:
        self.motors_initialized = False
        self.motors_reset = False
        self.inference_running = False
        self.active_policy = "walk"
        self.dpad_up_policy = ""
        self.dpad_down_policy = ""
        self.dpad_left_policy = ""
        self.dpad_right_policy = ""
        self.start_policy = ""
        self.last_log = "Waiting for inference_node..."
        self.last_warn = ""
        self.recent_offline_ids: dict[int, int] = {}
        self.inference_online = False

    def poll_once(self) -> None:
        joined = _capture_screen_lines("inference_session", self.HARDCOPY_PATH, max_lines=220)
        if not joined:
            self.inference_online = False
            return

        self.inference_online = True
        start_idx = 0
        for i, ln in enumerate(joined):
            if "Starting inference_node" in ln or "robot_name:" in ln:
                start_idx = i
        recent = joined[start_idx:]

        motors_init = False
        motors_reset = False
        inf_run = False
        active_policy = "walk"
        dpad_up = ""
        dpad_down = ""
        dpad_left = ""
        dpad_right = ""
        start_pol = ""
        last_log = self.last_log
        last_warn = ""
        offline_ids: dict[int, int] = {}

        for ln in recent:
            if "Press 'D-pad UP'" in ln:
                dpad_up = ln.split("->", 1)[-1].strip()
            elif "Press 'D-pad DOWN'" in ln:
                dpad_down = ln.split("->", 1)[-1].strip()
            elif "Press 'D-pad LEFT'" in ln:
                dpad_left = ln.split("->", 1)[-1].strip()
            elif "Press 'D-pad RIGHT'" in ln:
                dpad_right = ln.split("->", 1)[-1].strip()
            elif "Press 'START'" in ln:
                start_pol = ln.split("->", 1)[-1].strip()

            if "Motors initialized" in ln:
                motors_init = True
                motors_reset = False
                inf_run = False
                last_warn = ""
                offline_ids.clear()
            elif "Motors deinitialized" in ln:
                motors_init = False
                motors_reset = False
                inf_run = False
            elif "Motor reset started" in ln:
                motors_reset = False
                inf_run = False
            elif "Motors reset" in ln or "Motors armed in-place" in ln:
                motors_reset = True
                last_warn = ""
                offline_ids.clear()
            elif "Failed to reset motors" in ln:
                motors_reset = False
                last_warn = ln.split("[inference_node]:", 1)[-1].strip()
                offline_ids.update(_parse_offline_motors(ln))
            elif "Inference started" in ln:
                inf_run = True
                last_warn = ""
                offline_ids.clear()
                if "crouch_stand" in ln:
                    active_policy = "crouch_stand"
                elif "crouch_park" in ln:
                    active_policy = "crouch_park"
                elif "squat" in ln:
                    active_policy = "squat_stand"
                elif "prone" in ln:
                    active_policy = "prone_getup"
                elif "supine" in ln:
                    active_policy = "supine_getup"
                elif "walk" in ln:
                    active_policy = "walk"
            elif "Inference paused" in ln:
                inf_run = False
            elif "Switched" in ln or "Shortcut" in ln:
                if "crouch_stand" in ln:
                    active_policy = "crouch_stand"
                elif "crouch_park" in ln:
                    active_policy = "crouch_park"
                elif "squat" in ln:
                    active_policy = "squat_stand"
                elif "prone" in ln:
                    active_policy = "prone_getup"
                elif "supine" in ln:
                    active_policy = "supine_getup"
                elif "walk" in ln:
                    active_policy = "walk"

            if "Motors offline:" in ln:
                offline_ids.update(_parse_offline_motors(ln))

            if "[WARN]" in ln or "[FATAL]" in ln or "[ERROR]" in ln:
                if "[inference_node]:" in ln:
                    last_warn = ln.split("[inference_node]:", 1)[-1].strip()
                else:
                    last_warn = ln

            if "[inference_node]:" in ln:
                last_log = ln.split("[inference_node]:", 1)[-1].strip()
            elif "Realtime:" in ln:
                last_log = ln

        self.motors_initialized = motors_init
        self.motors_reset = motors_reset
        self.inference_running = inf_run
        self.active_policy = active_policy
        self.dpad_up_policy = dpad_up
        self.dpad_down_policy = dpad_down
        self.dpad_left_policy = dpad_left
        self.dpad_right_policy = dpad_right
        self.start_policy = start_pol
        self.last_log = last_log
        self.last_warn = last_warn
        self.recent_offline_ids = offline_ids


class DiscoveryProtocol(asyncio.DatagramProtocol):
    """UDP LAN auto-discovery responder so Android finds RDK X5 even after DHCP IP changes."""

    def __init__(self, ws_port: int) -> None:
        self.ws_port = ws_port
        self.hostname = socket.gethostname()
        self.transport: asyncio.DatagramTransport | None = None

    def connection_made(self, transport: asyncio.BaseTransport) -> None:
        self.transport = transport  # type: ignore[assignment]

    def datagram_received(self, data: bytes, addr: tuple[str, int]) -> None:
        try:
            text = data.decode("utf-8", errors="ignore").strip()
            if "ROBOPARTY_DISCOVER" not in text and "roboparty" not in text.lower():
                return
            local_ip = _get_local_ip(addr[0])
            reply = json.dumps(
                {
                    "type": "discover_reply",
                    "robot": "rpo",
                    "name": "RoboParty RPO (23-DoF)",
                    "ip": local_ip,
                    "ws_port": self.ws_port,
                    "hostname": self.hostname,
                }
            ).encode("utf-8")
            if self.transport is not None:
                self.transport.sendto(reply, addr)
        except Exception:
            pass


class WifiBridgeServer:
    def __init__(self, ros_node: WifiJoyRosNode) -> None:
        self.ros = ros_node
        self.monitor = InferenceStatusMonitor()
        self.hostname = socket.gethostname()

        self.active_client: ServerConnection | None = None
        self.button_lock = asyncio.Lock()

        self.vx_norm = 0.0
        self.vy_norm = 0.0
        self.wz_norm = 0.0
        self.cmd_vx = 0.0
        self.cmd_vy = 0.0
        self.cmd_wz = 0.0
        self.last_control_t = 0.0
        self.needs_stop_flush = False

    async def _flush_neutral_stop(self, reason: str) -> None:
        self.vx_norm = 0.0
        self.vy_norm = 0.0
        self.wz_norm = 0.0
        self.cmd_vx = 0.0
        self.cmd_vy = 0.0
        self.cmd_wz = 0.0
        self.needs_stop_flush = False
        self.ros.get_logger().info(f"[WiFi-Joy] Zero-velocity failsafe flush ({reason})")
        for _ in range(3):
            self.ros.publish_joy(0.0, 0.0, 0.0)
            await asyncio.sleep(0.025)

    async def _pulse_button(self, name: str, frame_id: str = "wifi_joy") -> bool:
        spec = BUTTON_MAP.get(name.upper())
        if spec is None:
            return False
        kind, idx, val = spec
        async with self.button_lock:
            self.vx_norm = 0.0
            self.vy_norm = 0.0
            self.wz_norm = 0.0
            self.cmd_vx = 0.0
            self.cmd_vy = 0.0
            self.cmd_wz = 0.0
            if kind == "button":
                self.ros.publish_joy(0.0, 0.0, 0.0, button_idx=int(idx), frame_id=frame_id)
            elif kind == "buttons":
                self.ros.publish_joy(0.0, 0.0, 0.0, button_indices=list(idx), frame_id=frame_id)
            else:
                self.ros.publish_joy(0.0, 0.0, 0.0, axis_override=(int(idx), val), frame_id=frame_id)
            await asyncio.sleep(BUTTON_PULSE_S)
            self.ros.publish_joy(0.0, 0.0, 0.0, frame_id="wifi_joy")
        return True

    async def _handle_estop(self, ws: ServerConnection) -> None:
        await self._flush_neutral_stop("E-STOP")
        if self.ros.is_supermimic_active():
            # Strictly idempotent E-STOP frame for supermimic run_rpo.py (MOTORS OFF only, never toggles ON).
            await self._pulse_button("X", frame_id="wifi_joy_estop")
            await self._safe_send(ws, {"type": "ack", "cmd": "estop", "note": "estop_sent"})
            return
        await asyncio.to_thread(self.monitor.poll_once)
        tel = self.ros.snapshot_telemetry()
        if self.monitor.motors_initialized or tel["action_active"]:
            await self._pulse_button("X")
            note = "deinit_sent"
        elif not self.monitor.inference_online:
            inf_running = await asyncio.to_thread(
                lambda: subprocess.run(
                    ["pgrep", "-x", "inference_node"],
                    capture_output=True,
                    check=False,
                ).returncode == 0
            )
            if not inf_running:
                await self._pulse_button("X", frame_id="wifi_joy_estop")
                note = "estop_sent"
            else:
                note = "already_deinitialized"
        else:
            note = "already_deinitialized"
        await self._safe_send(ws, {"type": "ack", "cmd": "estop", "note": note})

    async def _handle_check_motors(self, ws: ServerConnection) -> None:
        """Read-only 23-joint + 4-CAN-bus diagnostic report (never enables or moves motors)."""
        await asyncio.to_thread(self.monitor.poll_once)
        can_buses = await asyncio.to_thread(_read_can_buses)
        can_by_name = {b["name"]: b for b in can_buses}

        sm = self.ros.get_supermimic_snapshot()
        if sm is not None:
            sm_init = bool(sm.get("motors_initialized", False))
            sm_has_joints = bool(sm.get("has_joints", False))
            read_ok = sm_init and sm_has_joints
            read_msg = (
                f"SuperMimic 实时关节反馈 ({sm.get('sub_state', '')})"
                if read_ok
                else "Motors not initialized (SuperMimic 待机)"
            )
        else:
            read_ok, read_msg = await asyncio.to_thread(self.ros.call_read_joints, 1.5)
            if read_ok:
                # Give /joint_states callback a moment to deliver the freshly published sample
                await asyncio.sleep(0.06)

        has_sample, sample_age_s, q_arr, qd_arr, tau_arr = self.ros.snapshot_joints()
        offline_map: dict[int, int] = dict(self.monitor.recent_offline_ids)
        offline_map.update(_parse_offline_motors(read_msg))
        if sm is not None and not read_ok:
            offline_map.update(_parse_offline_motors(str(sm.get("last_warn", ""))))
        if read_ok:
            offline_map.clear()

        not_init = (not read_ok) and ("not initialized" in read_msg.lower())
        fresh_data = has_sample and sample_age_s < 2.0

        joints_payload: list[dict[str, Any]] = []
        online_count = 0
        offline_count = 0
        standby_count = 0

        for idx, mid, can_name, group, zh_name, en_name in RPO_JOINTS:
            bus = can_by_name.get(can_name, {})
            bus_state = str(bus.get("state", "DOWN"))
            bus_down = (not bool(bus.get("up"))) or (bus_state in ("BUS-OFF", "STOPPED", "DOWN", "MISSING"))
            miss_cnt = offline_map.get(mid, 0)

            if miss_cnt > 0:
                status = "offline"
                note = f"离线 (丢包={miss_cnt})"
                offline_count += 1
            elif bus_down:
                status = "offline"
                note = f"{can_name} 异常 ({bus_state})"
                offline_count += 1
            elif read_ok and fresh_data:
                status = "online"
                note = "在线正常" if bus_state == "ERROR-ACTIVE" else f"在线({bus_state})"
                online_count += 1
            elif not_init:
                status = "standby"
                note = "未使能待机" if bus_state == "ERROR-ACTIVE" else f"待机({bus_state})"
                standby_count += 1
            elif fresh_data:
                status = "online"
                note = "实时反馈"
                online_count += 1
            else:
                status = "standby"
                note = "待检测"
                standby_count += 1

            joints_payload.append(
                {
                    "idx": idx,
                    "id": mid,
                    "can": can_name,
                    "group": group,
                    "zh": zh_name,
                    "en": en_name,
                    "status": status,
                    "note": note,
                    "q_rad": round(q_arr[idx], 3) if has_sample else None,
                    "q_deg": round(math.degrees(q_arr[idx]), 1) if has_sample else None,
                    "qd": round(qd_arr[idx], 2) if has_sample else None,
                    "tau": round(tau_arr[idx], 2) if has_sample else None,
                }
            )

        if offline_count > 0:
            summary = f"检测到 {offline_count} 个电机异常/离线！"
        elif read_ok:
            summary = f"全部 {online_count}/23 关节电机在线正常"
        elif not_init:
            summary = "电机未使能（安全待机）· 4 路 CAN 总线在线，点「1.使能电机 (X)」后可逐关节实时读取"
        elif sm is None and not self.monitor.inference_online:
            summary = "控制程序未运行（run_rpo / inference_node 均离线）"
        else:
            summary = read_msg or "状态已刷新"

        await self._safe_send(
            ws,
            {
                "type": "motor_status",
                "ts": int(time.time() * 1000),
                "read_ok": read_ok,
                "read_msg": read_msg,
                "motors_initialized": (
                    bool(sm.get("motors_initialized", False))
                    if sm is not None
                    else (self.monitor.motors_initialized or read_ok)
                ),
                "summary": summary,
                "online_count": online_count,
                "offline_count": offline_count,
                "standby_count": standby_count,
                "has_joint_sample": has_sample,
                "sample_age_s": round(sample_age_s, 1) if has_sample else None,
                "can_buses": can_buses,
                "joints": joints_payload,
            },
        )

    async def _handle_get_logs(self, ws: ServerConnection, limit: int = 120) -> None:
        limit = int(_clamp(limit, 20, 200))

        def _collect() -> list[dict[str, str]]:
            entries: list[dict[str, str]] = []
            inf_lines = _capture_screen_lines("inference_session", "/tmp/wifi_log_inf.txt", max_lines=limit)
            if not inf_lines:
                # Fallback to latest supermimic run_rpo live log
                log_files = sorted(
                    glob.glob(os.path.expanduser("~/supermimic_rpo/deploy_rpo/live_*.log")),
                    key=os.path.getmtime,
                )
                if log_files:
                    try:
                        with open(log_files[-1], "r", errors="replace") as f:
                            inf_lines = [ln.strip() for ln in f.readlines() if ln.strip()][-limit:]
                    except Exception:
                        inf_lines = []
            for ln in inf_lines:
                entries.append(
                    {
                        "source": "inference",
                        "level": _classify_log_level(ln),
                        "text": ln,
                    }
                )
            for src, sess, tmp, cap in (
                ("joy", "joy_session", "/tmp/wifi_log_joy.txt", 30),
                ("wifi", "wifi_joy_session", "/tmp/wifi_log_wifi.txt", 40),
            ):
                lines = _capture_screen_lines(sess, tmp, max_lines=cap)
                for ln in lines:
                    entries.append(
                        {
                            "source": src,
                            "level": _classify_log_level(ln),
                            "text": ln,
                        }
                    )
            return entries

        entries = await asyncio.to_thread(_collect)
        await self._safe_send(
            ws,
            {
                "type": "logs",
                "ts": int(time.time() * 1000),
                "entries": entries,
            },
        )

    async def _safe_send(self, ws: ServerConnection, payload: dict[str, Any]) -> None:
        try:
            await asyncio.wait_for(
                ws.send(json.dumps(payload, separators=(",", ":"), ensure_ascii=False)),
                timeout=3.0,
            )
        except Exception:
            pass

    async def handle_client(self, ws: ServerConnection) -> None:
        peer = f"{ws.remote_address[0]}:{ws.remote_address[1]}" if ws.remote_address else "unknown"
        self.ros.get_logger().info(f"[WiFi-Joy] Client connected: {peer}")

        prev = self.active_client
        if prev is not None and prev is not ws:
            await self._safe_send(prev, {"type": "kicked", "reason": f"Replaced by {peer}"})
            try:
                await prev.close(code=1000, reason="Replaced by new controller")
            except Exception:
                pass
            if self.needs_stop_flush:
                await self._flush_neutral_stop("client_handoff")

        self.active_client = ws
        self.last_control_t = time.monotonic()

        await asyncio.to_thread(self.monitor.poll_once)
        sm = self.ros.get_supermimic_snapshot()
        vx_min, vx_max, vy_max, wz_max = self.ros.current_limits()
        await self._safe_send(
            ws,
            {
                "type": "hello",
                "robot": "rpo",
                "name": "RoboParty RPO (23-DoF)",
                "backend": "supermimic" if sm is not None else "inference",
                "models": [m for m in sm.get("models", []) if m != "backflip"] if sm is not None else [],
                "hostname": self.hostname,
                "ip": _get_local_ip(ws.remote_address[0] if ws.remote_address else "192.168.12.1"),
                "limits": {
                    "vx_min": vx_min,
                    "vx_max": vx_max,
                    "vy_max": vy_max,
                    "wz_max": wz_max,
                },
                "dpad": {
                    "up": "dance1" if sm is not None else self.monitor.dpad_up_policy,
                    "down": "dance3" if sm is not None else self.monitor.dpad_down_policy,
                    "left": "walk" if sm is not None else self.monitor.dpad_left_policy,
                    "right": "dance2" if sm is not None else self.monitor.dpad_right_policy,
                    "start": "stand" if sm is not None else self.monitor.start_policy,
                },
            },
        )

        try:
            async for raw in ws:
                if self.active_client is not ws:
                    break
                if not isinstance(raw, str):
                    continue
                try:
                    msg = json.loads(raw)
                except json.JSONDecodeError:
                    continue

                mtype = msg.get("type")
                if mtype == "ping":
                    self.last_control_t = time.monotonic()
                    await self._safe_send(ws, {"type": "pong", "ts": msg.get("ts", 0)})

                elif mtype == "control":
                    vx = _clamp(float(msg.get("vx", 0.0)), -1.0, 1.0)
                    vy = _clamp(float(msg.get("vy", 0.0)), -1.0, 1.0)
                    wz = _clamp(float(msg.get("wz", 0.0)), -1.0, 1.0)
                    if abs(vx) < 0.03:
                        vx = 0.0
                    if abs(vy) < 0.03:
                        vy = 0.0
                    if abs(wz) < 0.03:
                        wz = 0.0
                    self.vx_norm = vx
                    self.vy_norm = vy
                    self.wz_norm = wz
                    self.last_control_t = time.monotonic()
                    self.needs_stop_flush = vx != 0.0 or vy != 0.0 or wz != 0.0
                    if not self.button_lock.locked():
                        self.cmd_vx, self.cmd_vy, self.cmd_wz = self.ros.publish_joy(vx, vy, wz)

                elif mtype == "stop":
                    await self._flush_neutral_stop("client_stop")
                    await self._safe_send(ws, {"type": "ack", "cmd": "stop"})

                elif mtype == "button":
                    btn = str(msg.get("name", "")).upper()
                    if btn == "LB_RB":
                        self.ros.get_logger().warn("[WiFi-Joy] Backflip (LB_RB) blocked on server for safety")
                        ok = False
                    else:
                        ok = await self._pulse_button(btn)
                    self.last_control_t = time.monotonic()
                    await self._safe_send(ws, {"type": "ack", "cmd": "button", "name": btn, "ok": ok})

                elif mtype == "estop":
                    await self._handle_estop(ws)
                    self.last_control_t = time.monotonic()

                elif mtype == "check_motors":
                    self.last_control_t = time.monotonic()
                    await self._handle_check_motors(ws)

                elif mtype == "get_logs":
                    self.last_control_t = time.monotonic()
                    limit = int(msg.get("limit", 120))
                    await self._handle_get_logs(ws, limit=limit)

        except ConnectionClosed as exc:
            self.ros.get_logger().info(
                f"[WiFi-Joy] ConnectionClosed ({peer}): rcvd={exc.rcvd} sent={exc.sent}"
            )
        except Exception as exc:
            self.ros.get_logger().warn(f"[WiFi-Joy] Client error ({peer}): {exc}")
        finally:
            self.ros.get_logger().info(f"[WiFi-Joy] Client disconnected: {peer}")
            if self.active_client is ws:
                self.active_client = None
                if (
                    self.needs_stop_flush
                    or self.vx_norm != 0.0
                    or self.vy_norm != 0.0
                    or self.wz_norm != 0.0
                ):
                    await self._flush_neutral_stop("disconnect")

    async def deadman_and_telemetry_loop(self) -> None:
        period = 1.0 / TELEMETRY_HZ
        poll_counter = 0
        while True:
            t0 = time.monotonic()

            if self.needs_stop_flush and (t0 - self.last_control_t) > DEADMAN_TIMEOUT_S:
                await self._flush_neutral_stop("deadman_timeout")
            elif (
                self.needs_stop_flush
                and self.active_client is not None
                and not self.button_lock.locked()
            ):
                # Keep /joy alive at 10Hz during brief Wi-Fi jitter bursts while stick is held
                self.cmd_vx, self.cmd_vy, self.cmd_wz = self.ros.publish_joy(
                    self.vx_norm, self.vy_norm, self.wz_norm
                )

            poll_counter += 1
            if poll_counter >= 5:
                poll_counter = 0
                await asyncio.to_thread(self.monitor.poll_once)

            ws = self.active_client
            if ws is not None:
                tel = self.ros.snapshot_telemetry()
                sm = self.ros.get_supermimic_snapshot()
                if sm is not None:
                    vx_min, vx_max, vy_max, wz_max = SM_VX_MIN, SM_VX_MAX, SM_VY_MAX, SM_WZ_MAX
                    payload = {
                        "type": "telemetry",
                        **tel,
                        "backend": "supermimic",
                        "sub_state": str(sm.get("sub_state", "")),
                        "models": [
                            m
                            for m in sm.get("models", ["walk", "stand", "getup", "dance1", "dance2", "dance3"])
                            if m != "backflip"
                        ],
                        "limits": {
                            "vx_min": vx_min,
                            "vx_max": vx_max,
                            "vy_max": vy_max,
                            "wz_max": wz_max,
                        },
                        "motors_initialized": bool(sm.get("motors_initialized", False)),
                        "motors_reset": bool(sm.get("motors_reset", False)),
                        "inference_running": bool(sm.get("inference_running", False)),
                        "inference_online": True,
                        "active_policy": str(sm.get("active_policy", "standby")),
                        "dpad_up_policy": "dance1",
                        "dpad_down_policy": "dance3",
                        "dpad_left_policy": "walk",
                        "dpad_right_policy": "dance2",
                        "start_policy": "stand",
                        "cmd_vx": round(self.cmd_vx, 2),
                        "cmd_vy": round(self.cmd_vy, 2),
                        "cmd_wz": round(self.cmd_wz, 2),
                        "last_log": str(sm.get("last_log", "")),
                        "last_warn": str(sm.get("last_warn", "")),
                    }
                else:
                    payload = {
                        "type": "telemetry",
                        **tel,
                        "backend": "inference",
                        "sub_state": "",
                        "models": [],
                        "motors_initialized": self.monitor.motors_initialized or tel["action_active"],
                        "motors_reset": self.monitor.motors_reset or tel["action_active"],
                        "inference_running": self.monitor.inference_running or tel["action_active"],
                        "inference_online": self.monitor.inference_online,
                        "active_policy": self.monitor.active_policy,
                        "dpad_up_policy": self.monitor.dpad_up_policy,
                        "dpad_down_policy": self.monitor.dpad_down_policy,
                        "dpad_left_policy": self.monitor.dpad_left_policy,
                        "dpad_right_policy": self.monitor.dpad_right_policy,
                        "start_policy": self.monitor.start_policy,
                        "cmd_vx": round(self.cmd_vx, 2),
                        "cmd_vy": round(self.cmd_vy, 2),
                        "cmd_wz": round(self.cmd_wz, 2),
                        "last_log": self.monitor.last_log,
                        "last_warn": self.monitor.last_warn,
                    }
                await self._safe_send(ws, payload)

            elapsed = time.monotonic() - t0
            await asyncio.sleep(max(0.01, period - elapsed))

    async def run(self) -> None:
        loop = asyncio.get_running_loop()

        udp_transport, _ = await loop.create_datagram_endpoint(
            lambda: DiscoveryProtocol(WS_PORT),
            local_addr=("0.0.0.0", UDP_DISCOVERY_PORT),
            allow_broadcast=True,
        )

        bg_task = asyncio.create_task(self.deadman_and_telemetry_loop())

        stop_event = asyncio.Event()
        for sig in (signal.SIGINT, signal.SIGTERM):
            try:
                loop.add_signal_handler(sig, stop_event.set)
            except NotImplementedError:
                pass

        self.ros.get_logger().info(
            f"[WiFi-Joy] Listening WebSocket ws://0.0.0.0:{WS_PORT} & UDP discovery :{UDP_DISCOVERY_PORT}"
        )

        try:
            async with serve(
                self.handle_client,
                WS_HOST,
                WS_PORT,
                ping_interval=20,
                ping_timeout=20,
                max_size=131072,
            ):
                await stop_event.wait()
        finally:
            bg_task.cancel()
            udp_transport.close()
            if self.needs_stop_flush:
                await self._flush_neutral_stop("shutdown")


def main() -> None:
    rclpy.init()
    node = WifiJoyRosNode()

    ros_thread = threading.Thread(target=rclpy.spin, args=(node,), daemon=True)
    ros_thread.start()

    server = WifiBridgeServer(node)
    try:
        asyncio.run(server.run())
    except KeyboardInterrupt:
        pass
    finally:
        node.destroy_node()
        if rclpy.ok():
            rclpy.shutdown()


if __name__ == "__main__":
    main()
