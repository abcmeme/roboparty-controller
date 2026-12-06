import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/robot_state.dart';
import '../services/robot_client.dart';
import '../widgets/attitude_horizon.dart';
import '../widgets/connect_sheet.dart';
import '../widgets/hold_action_button.dart';
import '../widgets/log_viewer_dialog.dart';
import '../widgets/motor_status_dialog.dart';
import '../widgets/virtual_joystick.dart';

class ControllerScreen extends StatefulWidget {
  const ControllerScreen({super.key, required this.client});

  final RobotClient client;

  @override
  State<ControllerScreen> createState() => _ControllerScreenState();
}

class _ControllerScreenState extends State<ControllerScreen> {
  static const Color _actionGreen = Color(0xFF2CE5A7);

  RobotClient get client => widget.client;

  void _openConnectDialog() {
    showDialog<void>(
      context: context,
      builder: (_) => ConnectDialog(client: client),
    );
  }

  void _openMotorStatusDialog() {
    HapticFeedback.selectionClick();
    showDialog<void>(
      context: context,
      builder: (_) => MotorStatusDialog(client: client),
    );
  }

  void _openLogViewerDialog() {
    HapticFeedback.selectionClick();
    showDialog<void>(
      context: context,
      builder: (_) => LogViewerDialog(client: client),
    );
  }

  void _cycleSpeedGear() {
    HapticFeedback.selectionClick();
    final idx = (client.speedGear.index + 1) % SpeedGear.values.length;
    client.setSpeedGear(SpeedGear.values[idx]);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: client,
      builder: (context, _) {
        final tel = client.telemetry;
        final connected = client.isConnected;

        final movePad = VirtualJoystick(
          title: '移动控制',
          subtitle: '${client.targetVxMps.toStringAsFixed(2)} / ${client.targetVyMps.toStringAsFixed(2)}',
          accentColor: const Color(0xFF38BDF8),
          enabled: connected,
          topLabel: '前',
          bottomLabel: '后',
          leftLabel: '左移',
          rightLabel: '右移',
          onChanged: (x, y) => client.setMoveStick(x, y),
        );

        final turnPad = VirtualJoystick(
          title: '转向控制',
          subtitle: '${client.targetWzRad.toStringAsFixed(2)} rad/s',
          accentColor: const Color(0xFFA78BFA),
          horizontalOnly: true,
          enabled: connected,
          leftLabel: '↺ 左转',
          rightLabel: '右转 ↻',
          onChanged: (x, _) => client.setTurnStick(x),
        );

        return Scaffold(
          backgroundColor: const Color(0xFF0A0F1A),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              child: Column(
                children: [
                  _buildTopBar(tel, connected),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          flex: 3,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: client.swapSticks ? turnPad : movePad,
                          ),
                        ),
                        Expanded(
                          flex: 4,
                          child: _buildCenterDeck(tel, connected),
                        ),
                        Expanded(
                          flex: 3,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: client.swapSticks ? movePad : turnPad,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 5),
                  _buildBottomLogBar(tel, connected),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(RobotTelemetry tel, bool connected) {
    final Color connColor = switch (client.phase) {
      ConnectionPhase.connected => _actionGreen,
      ConnectionPhase.connecting => const Color(0xFFFFB74D),
      ConnectionPhase.disconnected => const Color(0xFFFF6B6B),
    };

    final String connLabel = switch (client.phase) {
      ConnectionPhase.connected => '${client.host}·${client.rttMs}ms',
      ConnectionPhase.connecting => '连接中...',
      ConnectionPhase.disconnected => '未连接·配对',
    };

    final (String stateText, Color stateColor) = !connected
        ? ('离线', Colors.white38)
        : tel.subState.isNotEmpty
            ? (
                tel.subState,
                tel.inferenceRunning || tel.motorsReset || tel.motorsInitialized
                    ? _actionGreen
                    : Colors.white60,
              )
            : tel.inferenceRunning
                ? ('推理中', _actionGreen)
                : tel.motorsReset
                    ? ('已复位', _actionGreen)
                    : tel.motorsInitialized
                        ? ('已使能', _actionGreen)
                        : ('待机', Colors.white60);

    final bool hasWarn = tel.lastWarn.isNotEmpty;

    return SizedBox(
      height: 38,
      child: Row(
        children: [
          // Scrollable left/middle controls so narrow phones never overflow
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  // Connection pill
                  InkWell(
                    onTap: _openConnectDialog,
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF121B2B),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: connColor.withValues(alpha: 0.55)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            connected ? Icons.wifi : Icons.wifi_off,
                            size: 14,
                            color: connColor,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            connLabel,
                            style: TextStyle(
                              color: connColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  // Robot live state pill
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      color: stateColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: stateColor.withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: stateColor),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          stateText,
                          style: TextStyle(
                            color: stateColor,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  // Motor Diagnostics Button (23 joints popup)
                  _topToolPill(
                    icon: Icons.memory,
                    label: '电机检测',
                    accent: _actionGreen,
                    onTap: _openMotorStatusDialog,
                  ),
                  const SizedBox(width: 6),
                  // Live Log Viewer Button
                  _topToolPill(
                    icon: Icons.article_outlined,
                    label: '显示日志',
                    accent: hasWarn ? const Color(0xFFFFB74D) : _actionGreen,
                    showDot: hasWarn,
                    onTap: _openLogViewerDialog,
                  ),
                  const SizedBox(width: 6),
                  // Speed gear toggle
                  _topToolPill(
                    icon: Icons.speed,
                    label: client.speedGear.label,
                    accent: const Color(0xFF38BDF8),
                    onTap: _cycleSpeedGear,
                  ),
                  const SizedBox(width: 6),
                  // Swap stick layout button
                  _topToolPill(
                    icon: Icons.swap_horiz,
                    label: client.swapSticks ? '左转右移' : '左移右转',
                    accent: const Color(0xFFA78BFA),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      client.toggleSwapSticks();
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Always pinned Emergency Stop button on top-right
          ElevatedButton.icon(
            onPressed: () {
              HapticFeedback.heavyImpact();
              client.sendEstop();
            },
            icon: const Icon(Icons.power_settings_new, size: 15),
            label: const Text('急停失能'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 0),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
              textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Widget _topToolPill({
    required IconData icon,
    required String label,
    required Color accent,
    required VoidCallback onTap,
    bool showDot = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF121B2B),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: accent.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: accent),
            const SizedBox(width: 4),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (showDot) ...[
              const SizedBox(width: 4),
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFFF5252),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCenterDeck(RobotTelemetry tel, bool connected) {
    final bool isSupermimic = tel.backend == 'supermimic' || !connected;
    final bool hasWalk = tel.models.isEmpty || tel.models.contains('walk');
    final bool hasFlip = tel.models.isEmpty || tel.models.contains('backflip');
    final bool hasDance1 = tel.models.isEmpty || tel.models.contains('dance1');
    final bool hasDance2 = tel.models.isEmpty || tel.models.contains('dance2');
    final bool hasDance3 = tel.models.isEmpty || tel.models.contains('dance3');

    final bool hasProne = tel.dpadUpPolicy.contains('prone') || !connected;
    final bool hasSupine = tel.dpadDownPolicy.contains('supine') || !connected;
    final bool hasPark =
        tel.dpadRightPolicy.contains('crouch_park') ||
        tel.dpadRightPolicy.contains('squat') ||
        !connected;
    final bool hasCrouchStand = tel.startPolicy.contains('crouch_stand') || !connected;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AttitudeHorizonCard(
            telemetry: tel,
            connected: connected,
            targetVx: client.targetVxMps,
            targetVy: client.targetVyMps,
            targetWz: client.targetWzRad,
          ),
          const SizedBox(height: 7),
          // Core Lifecycle Controls: X -> A -> B (unified user controller logic)
          Row(
            children: [
              Expanded(
                child: SafetyActionButton(
                  label: tel.motorsInitialized ? '失能电机' : '1.使能电机',
                  sublabel: 'X 键',
                  icon: tel.motorsInitialized ? Icons.bolt : Icons.power_settings_new,
                  color: _actionGreen,
                  enabled: connected,
                  active: tel.motorsInitialized,
                  height: 44,
                  onTrigger: () => client.sendButton('X'),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SafetyActionButton(
                  label: '2.站立复位',
                  sublabel: 'A 键 (4s)',
                  icon: Icons.accessibility_new,
                  color: _actionGreen,
                  enabled: connected,
                  active: tel.motorsReset && !tel.inferenceRunning,
                  height: 44,
                  onTrigger: () => client.sendButton('A'),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SafetyActionButton(
                  label: tel.inferenceRunning ? '暂停推理' : '3.启动推理',
                  sublabel: 'B 键',
                  icon: tel.inferenceRunning ? Icons.pause_circle : Icons.play_circle,
                  color: _actionGreen,
                  enabled: connected,
                  active: tel.inferenceRunning,
                  height: 44,
                  onTrigger: () => client.sendButton('B'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (isSupermimic) ...[
            // Robot Model Row 1: Walk + Stand/Getup + Backflip
            Row(
              children: [
                if (hasWalk) ...[
                  Expanded(
                    child: SafetyActionButton(
                      label: '行走模式',
                      sublabel: '← 摇杆行走',
                      icon: Icons.directions_walk,
                      color: _actionGreen,
                      enabled: connected,
                      active: connected && tel.activePolicy == 'walk',
                      height: 44,
                      onTrigger: () => client.sendButton('DPAD_LEFT'),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: SafetyActionButton(
                    label: '站立/起身',
                    sublabel: '停舞·自动起身',
                    icon: Icons.self_improvement,
                    color: const Color(0xFF38BDF8),
                    enabled: connected,
                    active: connected &&
                        (tel.activePolicy == 'stand' || tel.activePolicy == 'getup'),
                    height: 44,
                    onTrigger: () => client.sendButton('START'),
                  ),
                ),
                if (hasFlip) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: SafetyActionButton(
                      label: '后空翻',
                      sublabel: '长按 LB+RB',
                      icon: Icons.flip_camera_android,
                      color: const Color(0xFFF59E0B),
                      enabled: connected,
                      active: connected && tel.activePolicy == 'backflip',
                      height: 44,
                      holdDuration: const Duration(milliseconds: 550),
                      onTrigger: () => client.sendButton('LB_RB'),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            // Robot Model Row 2: 3 Dances (hold 0.55s safety guard)
            Row(
              children: [
                if (hasDance1)
                  Expanded(
                    child: SafetyActionButton(
                      label: '舞蹈1·胜利舞',
                      sublabel: '长按 ↑',
                      icon: Icons.music_note,
                      color: _actionGreen,
                      enabled: connected,
                      active: connected && tel.activePolicy == 'dance1',
                      height: 44,
                      holdDuration: const Duration(milliseconds: 550),
                      onTrigger: () => client.sendButton('DPAD_UP'),
                    ),
                  ),
                if (hasDance1 && (hasDance2 || hasDance3)) const SizedBox(width: 6),
                if (hasDance2)
                  Expanded(
                    child: SafetyActionButton(
                      label: '舞蹈2·街舞',
                      sublabel: '长按 →',
                      icon: Icons.music_note,
                      color: _actionGreen,
                      enabled: connected,
                      active: connected && tel.activePolicy == 'dance2',
                      height: 44,
                      holdDuration: const Duration(milliseconds: 550),
                      onTrigger: () => client.sendButton('DPAD_RIGHT'),
                    ),
                  ),
                if (hasDance2 && hasDance3) const SizedBox(width: 6),
                if (hasDance3)
                  Expanded(
                    child: SafetyActionButton(
                      label: '舞蹈3·拉丁舞',
                      sublabel: '长按 ↓',
                      icon: Icons.music_note,
                      color: _actionGreen,
                      enabled: connected,
                      active: connected && tel.activePolicy == 'dance3',
                      height: 44,
                      holdDuration: const Duration(milliseconds: 550),
                      onTrigger: () => client.sendButton('DPAD_DOWN'),
                    ),
                  ),
              ],
            ),
          ] else ...[
            // Legacy roboparty_inference Policy Shortcuts
            Row(
              children: [
                Expanded(
                  child: SafetyActionButton(
                    label: '走跑停',
                    sublabel: '← 行走',
                    icon: Icons.directions_walk,
                    color: _actionGreen,
                    enabled: connected,
                    active: connected && tel.activePolicy == 'walk',
                    height: 44,
                    onTrigger: () => client.sendButton('DPAD_LEFT'),
                  ),
                ),
                if (hasPark) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: SafetyActionButton(
                      label: '蹲下关机',
                      sublabel: '长按 →',
                      icon: Icons.airline_seat_legroom_reduced,
                      color: const Color(0xFFF59E0B),
                      enabled: connected,
                      active: connected && tel.activePolicy == 'crouch_park',
                      height: 44,
                      holdDuration: const Duration(milliseconds: 550),
                      onTrigger: () => client.sendButton('DPAD_RIGHT'),
                    ),
                  ),
                ],
                if (hasCrouchStand) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: SafetyActionButton(
                      label: '蹲姿站立',
                      sublabel: '长按 免复位',
                      icon: Icons.north_east,
                      color: const Color(0xFF38BDF8),
                      enabled: connected,
                      active: connected && tel.activePolicy == 'crouch_stand',
                      height: 44,
                      holdDuration: const Duration(milliseconds: 550),
                      onTrigger: () => client.sendButton('START'),
                    ),
                  ),
                ],
              ],
            ),
            if (hasSupine || hasProne) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  if (hasSupine)
                    Expanded(
                      child: SafetyActionButton(
                        label: '躺着起身',
                        sublabel: '长按 ↓ 触发',
                        icon: Icons.airline_seat_flat,
                        color: _actionGreen,
                        enabled: connected,
                        active: connected && tel.activePolicy == 'supine_getup',
                        height: 44,
                        holdDuration: const Duration(milliseconds: 550),
                        onTrigger: () => client.sendButton('DPAD_DOWN'),
                      ),
                    ),
                  if (hasSupine && hasProne) const SizedBox(width: 6),
                  if (hasProne)
                    Expanded(
                      child: SafetyActionButton(
                        label: '趴着起身',
                        sublabel: '长按 ↑ 触发',
                        icon: Icons.self_improvement,
                        color: _actionGreen,
                        enabled: connected,
                        active: connected && tel.activePolicy == 'prone_getup',
                        height: 44,
                        holdDuration: const Duration(milliseconds: 550),
                        onTrigger: () => client.sendButton('DPAD_UP'),
                      ),
                    ),
                ],
              ),
            ],
          ],
          const SizedBox(height: 5),
          Text(
            connected
                ? '断连 0.4s 自动停机 · 舞蹈/后空翻长按防误触 · 保持吊装保护'
                : '请点左上角连接机器人（默认 ${client.host}:${client.port}）',
            style: const TextStyle(color: Colors.white38, fontSize: 10),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildBottomLogBar(RobotTelemetry tel, bool connected) {
    final String? err = client.errorMessage;
    final bool hasWarn = (err != null && err.isNotEmpty) || tel.lastWarn.isNotEmpty;
    final String text = (err != null && err.isNotEmpty)
        ? err
        : tel.lastWarn.isNotEmpty
            ? '⚠ ${tel.lastWarn}'
            : connected
                ? tel.lastLog
                : 'Wi-Fi 遥控待机中 · 点击此处或顶部「显示日志」查看完整日志';

    return InkWell(
      onTap: _openLogViewerDialog,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: hasWarn ? const Color(0xFF35181C) : const Color(0xFF101827),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: hasWarn
                ? const Color(0xFFFF5252).withValues(alpha: 0.5)
                : Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          children: [
            Icon(
              hasWarn ? Icons.warning_amber_rounded : Icons.terminal,
              size: 13,
              color: hasWarn ? const Color(0xFFFF8A80) : Colors.white38,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: hasWarn ? const Color(0xFFFFAB91) : Colors.white60,
                  fontSize: 10.5,
                  fontFamily: 'monospace',
                ),
              ),
            ),
            if (connected && tel.jointRateHz > 0)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  'CAN ${tel.jointRateHz.toStringAsFixed(0)}Hz',
                  style: const TextStyle(
                    color: _actionGreen,
                    fontSize: 10,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            const Text(
              '查看全部 ›',
              style: TextStyle(color: Colors.white38, fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }
}
