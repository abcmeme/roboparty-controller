import 'dart:async';

import 'package:flutter/material.dart';

import '../models/robot_state.dart';
import '../services/robot_client.dart';

class MotorStatusDialog extends StatefulWidget {
  const MotorStatusDialog({super.key, required this.client});

  final RobotClient client;

  @override
  State<MotorStatusDialog> createState() => _MotorStatusDialogState();
}

class _MotorStatusDialogState extends State<MotorStatusDialog> {
  static const Color _green = Color(0xFF2CE5A7);
  static const Color _red = Color(0xFFFF5252);
  static const Color _amber = Color(0xFFFFB74D);

  bool _autoRefresh = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.client.requestMotorCheck();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggleAutoRefresh() {
    setState(() {
      _autoRefresh = !_autoRefresh;
    });
    _timer?.cancel();
    if (_autoRefresh) {
      _timer = Timer.periodic(const Duration(milliseconds: 1200), (_) {
        if (mounted && widget.client.isConnected) {
          widget.client.requestMotorCheck();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: const Color(0xFF0E1626),
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: SizedBox(
        width: screen.width * 0.92,
        height: screen.height * 0.90,
        child: ListenableBuilder(
          listenable: widget.client,
          builder: (context, _) {
            final report = widget.client.motorStatus;
            final connected = widget.client.isConnected;
            final checking = widget.client.checkingMotors;

            return Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(report, connected, checking),
                  const SizedBox(height: 8),
                  if (report != null) ...[
                    _buildCanStrip(report.canBuses),
                    const SizedBox(height: 8),
                  ],
                  Expanded(
                    child: !connected
                        ? _buildEmptyState('未连接机器人，请先通过 Wi-Fi 连接 RDK X5')
                        : report == null
                            ? _buildLoadingState()
                            : _buildJointGroups(report),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(MotorStatusReport? report, bool connected, bool checking) {
    Color summaryColor = Colors.white54;
    String summaryText = connected ? '正在检测 23 关节电机...' : '离线';
    if (report != null) {
      summaryText = report.summary;
      if (report.offlineCount > 0) {
        summaryColor = _red;
      } else if (report.readOk) {
        summaryColor = _green;
      } else {
        summaryColor = _amber;
      }
    }

    return Row(
      children: [
        const Icon(Icons.memory, color: _green, size: 19),
        const SizedBox(width: 8),
        const Text(
          '23 关节电机检测',
          style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: summaryColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: summaryColor.withValues(alpha: 0.45)),
            ),
            child: Text(
              summaryText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: summaryColor,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        InkWell(
          onTap: connected ? _toggleAutoRefresh : null,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: _autoRefresh ? _green.withValues(alpha: 0.2) : const Color(0xFF152034),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _autoRefresh ? _green : Colors.white.withValues(alpha: 0.16),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.autorenew,
                  size: 14,
                  color: _autoRefresh ? _green : Colors.white60,
                ),
                const SizedBox(width: 4),
                Text(
                  _autoRefresh ? '自动刷新开' : '自动刷新',
                  style: TextStyle(
                    color: _autoRefresh ? _green : Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        ElevatedButton.icon(
          onPressed: connected && !checking ? widget.client.requestMotorCheck : null,
          icon: checking
              ? const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                )
              : const Icon(Icons.refresh, size: 15),
          label: const Text('重新检测'),
          style: ElevatedButton.styleFrom(
            backgroundColor: _green,
            foregroundColor: const Color(0xFF062016),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
            minimumSize: const Size(0, 32),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close, color: Colors.white70, size: 20),
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }

  Widget _buildCanStrip(List<CanBusInfo> buses) {
    return Row(
      children: buses.map((bus) {
        final ok = bus.isHealthy;
        final c = ok ? _green : _red;
        final rxK = bus.rxPackets >= 1000
            ? '${(bus.rxPackets / 1000).toStringAsFixed(1)}k'
            : '${bus.rxPackets}';
        return Expanded(
          child: Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF131D30),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: c),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${bus.name.toUpperCase()} · ${bus.state} · RX $rxK · Err ${bus.busErrors}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: ok ? Colors.white70 : _red,
                      fontSize: 10,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildJointGroups(MotorStatusReport report) {
    final groups = <String, List<JointMotorInfo>>{};
    for (final j in report.joints) {
      final key = (j.group == '右腿' || j.group == '躯干') ? '右腿 & 躯干 (can1)' : '${j.group} (${j.can})';
      groups.putIfAbsent(key, () => []).add(j);
    }

    return ListView(
      children: groups.entries.map((entry) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text(
                  entry.key,
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth > 680 ? 4 : 3;
                  const gap = 6.0;
                  final itemW = (constraints.maxWidth - gap * (cols - 1)) / cols;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: entry.value.map((j) => _buildJointCard(j, itemW)).toList(),
                  );
                },
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildJointCard(JointMotorInfo j, double width) {
    final (Color c, String badge) = switch (j.status) {
      'online' => (_green, j.note.isEmpty ? '在线' : j.note),
      'offline' => (_red, j.note.isEmpty ? '离线' : j.note),
      _ => (Colors.white38, j.note.isEmpty ? '待机' : j.note),
    };

    final tauAbs = (j.tau ?? 0.0).abs();
    final Color tauColor = tauAbs > 45
        ? _red
        : tauAbs > 25
            ? _amber
            : Colors.white70;

    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: j.status == 'offline' ? const Color(0xFF2B1419) : const Color(0xFF141F33),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: c.withValues(alpha: j.status == 'offline' ? 0.8 : 0.35),
          width: j.status == 'offline' ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(shape: BoxShape.circle, color: c),
              ),
              const SizedBox(width: 5),
              Text(
                '#${j.id.toString().padLeft(2, '0')}',
                style: TextStyle(
                  color: c,
                  fontSize: 10.5,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  j.zh,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: c.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  badge,
                  style: TextStyle(color: c, fontSize: 9, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: Text(
                  j.qDeg != null
                      ? '角 ${j.qDeg!.toStringAsFixed(1)}°'
                      : '角 --',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 10,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  j.qd != null ? '速 ${j.qd!.toStringAsFixed(1)}' : '速 --',
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 10,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              Text(
                j.tau != null ? '${j.tau!.toStringAsFixed(1)}Nm' : '--',
                style: TextStyle(
                  color: tauColor,
                  fontSize: 10,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingState() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: _green, strokeWidth: 2.5),
          SizedBox(height: 10),
          Text('正在读取 23 个关节电机与 CAN 总线状态...', style: TextStyle(color: Colors.white60, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _buildEmptyState(String msg) {
    return Center(
      child: Text(msg, style: const TextStyle(color: Colors.white54, fontSize: 13)),
    );
  }
}
