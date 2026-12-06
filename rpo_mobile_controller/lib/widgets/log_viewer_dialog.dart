import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/robot_state.dart';
import '../services/robot_client.dart';

enum _LogFilter {
  all('全部'),
  inference('推理节点'),
  warnError('仅告警/错误'),
  io('手柄/Wi-Fi');

  const _LogFilter(this.label);
  final String label;
}

class LogViewerDialog extends StatefulWidget {
  const LogViewerDialog({super.key, required this.client});

  final RobotClient client;

  @override
  State<LogViewerDialog> createState() => _LogViewerDialogState();
}

class _LogViewerDialogState extends State<LogViewerDialog> {
  static const Color _green = Color(0xFF2CE5A7);
  static const Color _red = Color(0xFFFF6B6B);
  static const Color _amber = Color(0xFFFFB74D);

  final ScrollController _scrollCtrl = ScrollController();
  _LogFilter _filter = _LogFilter.all;
  bool _autoRefresh = true;
  Timer? _timer;
  int _lastCount = 0;

  @override
  void initState() {
    super.initState();
    widget.client.requestLogs(limit: 140);
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    if (_autoRefresh) {
      _timer = Timer.periodic(const Duration(milliseconds: 1500), (_) {
        if (mounted && widget.client.isConnected) {
          widget.client.requestLogs(limit: 140);
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  List<LogEntry> _applyFilter(List<LogEntry> entries) {
    return switch (_filter) {
      _LogFilter.all => entries,
      _LogFilter.inference => entries.where((e) => e.source == 'inference').toList(),
      _LogFilter.warnError =>
        entries.where((e) => e.level == 'warn' || e.level == 'error').toList(),
      _LogFilter.io => entries.where((e) => e.source == 'joy' || e.source == 'wifi').toList(),
    };
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: const Color(0xFF0A111E),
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
            final connected = widget.client.isConnected;
            final filtered = _applyFilter(widget.client.logEntries);
            if (filtered.length != _lastCount) {
              _lastCount = filtered.length;
              _scrollToBottom();
            }

            return Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(connected, filtered),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF060A12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                      ),
                      child: !connected
                          ? const Center(
                              child: Text(
                                '未连接机器人，连接 Wi-Fi 后可查看实时运行日志',
                                style: TextStyle(color: Colors.white54, fontSize: 12.5),
                              ),
                            )
                          : filtered.isEmpty
                              ? Center(
                                  child: Text(
                                    widget.client.loadingLogs ? '正在拉取日志...' : '当前筛选下暂无日志',
                                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                                  ),
                                )
                              : ListView.builder(
                                  controller: _scrollCtrl,
                                  padding: const EdgeInsets.all(8),
                                  itemCount: filtered.length,
                                  itemBuilder: (_, idx) => _buildLogRow(filtered[idx]),
                                ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(bool connected, List<LogEntry> filtered) {
    return Row(
      children: [
        const Icon(Icons.terminal, color: _green, size: 18),
        const SizedBox(width: 6),
        const Text(
          '实时日志',
          style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _LogFilter.values.map((f) {
                final selected = _filter == f;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    onTap: () => setState(() => _filter = f),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: selected ? _green.withValues(alpha: 0.22) : const Color(0xFF141E30),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: selected ? _green : Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Text(
                        f.label,
                        style: TextStyle(
                          color: selected ? _green : Colors.white70,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        const SizedBox(width: 6),
        InkWell(
          onTap: () {
            setState(() => _autoRefresh = !_autoRefresh);
            _startTimer();
          },
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: _autoRefresh ? _green.withValues(alpha: 0.18) : const Color(0xFF141E30),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _autoRefresh ? _green : Colors.white.withValues(alpha: 0.14),
              ),
            ),
            child: Text(
              _autoRefresh ? '实时开' : '实时关',
              style: TextStyle(
                color: _autoRefresh ? _green : Colors.white60,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton(
          tooltip: '复制日志',
          onPressed: filtered.isEmpty
              ? null
              : () {
                  final txt = filtered.map((e) => '[${e.source.toUpperCase()}] ${e.text}').join('\n');
                  Clipboard.setData(ClipboardData(text: txt));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('已复制当前日志到剪贴板'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                },
          icon: const Icon(Icons.copy, color: Colors.white70, size: 17),
          visualDensity: VisualDensity.compact,
        ),
        IconButton(
          tooltip: '立即刷新',
          onPressed: connected ? () => widget.client.requestLogs(limit: 140) : null,
          icon: const Icon(Icons.refresh, color: _green, size: 18),
          visualDensity: VisualDensity.compact,
        ),
        IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close, color: Colors.white70, size: 20),
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }

  Widget _buildLogRow(LogEntry entry) {
    final Color textColor = switch (entry.level) {
      'error' => _red,
      'warn' => _amber,
      'ok' => _green,
      _ => const Color(0xFFCBD5E1),
    };
    final String tag = switch (entry.source) {
      'inference' => 'INF',
      'joy' => 'JOY',
      'wifi' => 'WIFI',
      _ => entry.source.toUpperCase(),
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 3),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: entry.level == 'error'
            ? _red.withValues(alpha: 0.10)
            : entry.level == 'warn'
                ? _amber.withValues(alpha: 0.08)
                : Colors.transparent,
        borderRadius: BorderRadius.circular(4),
        border: entry.level == 'error' || entry.level == 'warn'
            ? Border(left: BorderSide(color: textColor, width: 2.5))
            : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 1),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              tag,
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 9,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              entry.text,
              style: TextStyle(
                color: textColor,
                fontSize: 10.5,
                fontFamily: 'monospace',
                height: 1.25,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
