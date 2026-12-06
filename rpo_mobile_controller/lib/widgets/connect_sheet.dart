import 'package:flutter/material.dart';

import '../models/robot_state.dart';
import '../services/robot_client.dart';

class ConnectDialog extends StatefulWidget {
  const ConnectDialog({super.key, required this.client});

  final RobotClient client;

  @override
  State<ConnectDialog> createState() => _ConnectDialogState();
}

class _ConnectDialogState extends State<ConnectDialog> {
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  bool _scanning = false;
  List<DiscoveredRobot> _found = const [];
  String? _scanNote;

  @override
  void initState() {
    super.initState();
    _hostCtrl = TextEditingController(text: widget.client.host);
    _portCtrl = TextEditingController(text: widget.client.port.toString());
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanLan() async {
    setState(() {
      _scanning = true;
      _scanNote = '正在通过 Wi-Fi UDP 广播扫描 RDK X5...';
    });
    final list = await widget.client.discoverRobots();
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _found = list;
      _scanNote = list.isEmpty
          ? '未扫描到设备：请确认手机与 RDK X5 在同一 Wi-Fi，或手动输入 IP'
          : '发现 ${list.length} 台机器人，点击直接连接';
    });
  }

  Future<void> _connectTo(String ip, int port) async {
    Navigator.of(context).pop();
    await widget.client.connect(newHost: ip, newPort: port);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF101827),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.wifi, color: Color(0xFF38BDF8), size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Wi-Fi 连接 RoboParty RPO',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (widget.client.isConnected)
                    TextButton(
                      onPressed: () {
                        widget.client.disconnect();
                        Navigator.of(context).pop();
                      },
                      child: const Text('断开连接', style: TextStyle(color: Color(0xFFFF6B6B))),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _hostCtrl,
                      keyboardType: TextInputType.url,
                      style: const TextStyle(color: Colors.white, fontFamily: 'monospace'),
                      decoration: InputDecoration(
                        labelText: 'RDK X5 IP 地址',
                        labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                        filled: true,
                        fillColor: const Color(0xFF0A101B),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 1,
                    child: TextField(
                      controller: _portCtrl,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(color: Colors.white, fontFamily: 'monospace'),
                      decoration: InputDecoration(
                        labelText: '端口',
                        labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                        filled: true,
                        fillColor: const Color(0xFF0A101B),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _scanning ? null : _scanLan,
                      icon: _scanning
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.radar, size: 17),
                      label: Text(_scanning ? '扫描中...' : '自动扫描局域网'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF38BDF8),
                        side: const BorderSide(color: Color(0xFF38BDF8)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        final p = int.tryParse(_portCtrl.text.trim()) ?? 8765;
                        _connectTo(_hostCtrl.text.trim(), p);
                      },
                      icon: const Icon(Icons.link, size: 17),
                      label: const Text('立即连接'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                    ),
                  ),
                ],
              ),
              if (_scanNote != null) ...[
                const SizedBox(height: 10),
                Text(
                  _scanNote!,
                  style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                ),
              ],
              if (_found.isNotEmpty) ...[
                const SizedBox(height: 8),
                ..._found.map(
                  (r) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _connectTo(r.ip, r.wsPort),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF162235),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFF2CE5A7).withValues(alpha: 0.45)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.smart_toy, color: Color(0xFF2CE5A7), size: 18),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    r.name,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${r.ip}:${r.wsPort}  (${r.hostname})',
                                    style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 11,
                                      fontFamily: 'monospace',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Text(
                              '连接 →',
                              style: TextStyle(
                                color: Color(0xFF2CE5A7),
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
