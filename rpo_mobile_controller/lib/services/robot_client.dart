import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/robot_state.dart';

class RobotClient extends ChangeNotifier {
  static const _platform = MethodChannel('com.roboparty.rpo_controller/platform');
  static const int discoveryPort = 8766;

  String host = '192.168.12.1';
  int port = 8765;
  SpeedGear speedGear = SpeedGear.standard;
  bool swapSticks = false; // false: 左移动/右转向 (手游习惯); true: 左转向/右移动 (Xbox习惯)

  ConnectionPhase phase = ConnectionPhase.disconnected;
  String? errorMessage;
  int rttMs = 0;
  String robotName = 'RoboParty RPO';
  ControlLimits limits = const ControlLimits();
  RobotTelemetry telemetry = const RobotTelemetry();
  MotorStatusReport? motorStatus;
  bool checkingMotors = false;
  List<LogEntry> logEntries = const [];
  bool loadingLogs = false;

  // Normalized joystick inputs [-1, 1] before speed scaling
  double _rawVx = 0.0;
  double _rawVy = 0.0;
  double _rawWz = 0.0;

  double get rawVx => _rawVx;
  double get rawVy => _rawVy;
  double get rawWz => _rawWz;

  double get scaledVx => _rawVx * speedGear.scale;
  double get scaledVy => _rawVy * speedGear.scale;
  double get scaledWz => _rawWz * speedGear.scale;

  double get targetVxMps =>
      scaledVx >= 0 ? scaledVx * limits.vxMax : scaledVx * limits.vxMin.abs();
  double get targetVyMps => scaledVy * limits.vyMax;
  double get targetWzRad => scaledWz * limits.wzMax;

  bool get isConnected => phase == ConnectionPhase.connected;

  WebSocket? _ws;
  StreamSubscription? _wsSub;
  Timer? _controlTimer;
  Timer? _pingTimer;
  int _zeroFlushRemaining = 0;
  int _seq = 0;

  Future<void> init() async {
    try {
      final res = await _platform.invokeMapMethod<String, dynamic>('loadPrefs');
      if (res != null) {
        host = (res['host'] as String?) ?? host;
        port = (res['port'] as int?) ?? port;
        final gearIdx = (res['speedGear'] as int?) ?? 1;
        speedGear = SpeedGear.values[gearIdx.clamp(0, SpeedGear.values.length - 1)];
        swapSticks = (res['swapSticks'] as bool?) ?? false;
        notifyListeners();
      }
    } catch (_) {
      // Running in widget tests or non-Android host
    }
  }

  Future<void> _savePrefs() async {
    try {
      await _platform.invokeMethod('savePrefs', {
        'host': host,
        'port': port,
        'speedGear': speedGear.index,
        'swapSticks': swapSticks,
      });
    } catch (_) {}
  }

  void setSpeedGear(SpeedGear gear) {
    speedGear = gear;
    _savePrefs();
    notifyListeners();
  }

  void toggleSwapSticks() {
    swapSticks = !swapSticks;
    _savePrefs();
    notifyListeners();
  }

  Future<void> connect({String? newHost, int? newPort}) async {
    if (newHost != null && newHost.trim().isNotEmpty) {
      host = newHost.trim();
    }
    if (newPort != null && newPort > 0 && newPort < 65536) {
      port = newPort;
    }
    await _savePrefs();
    await disconnect(silent: true);

    phase = ConnectionPhase.connecting;
    errorMessage = null;
    notifyListeners();

    try {
      final uri = 'ws://$host:$port';
      final ws = await WebSocket.connect(uri).timeout(const Duration(seconds: 8));
      ws.pingInterval = const Duration(seconds: 15);
      _ws = ws;
      phase = ConnectionPhase.connected;
      errorMessage = null;
      notifyListeners();

      _wsSub = ws.listen(
        _onMessage,
        onError: (Object err) {
          errorMessage = '连接错误: $err';
          _handleDisconnect();
        },
        onDone: () {
          if (phase == ConnectionPhase.connected) {
            errorMessage = '与机器人连接已断开';
          }
          _handleDisconnect();
        },
        cancelOnError: true,
      );

      _startTimers();
      _sendPing();
    } catch (e) {
      errorMessage = '无法连接到 $host:$port（请确认在同一 Wi-Fi）';
      phase = ConnectionPhase.disconnected;
      notifyListeners();
    }
  }

  Future<void> disconnect({bool silent = false}) async {
    _stopTimers();
    _rawVx = 0.0;
    _rawVy = 0.0;
    _rawWz = 0.0;
    _zeroFlushRemaining = 0;

    if (_ws != null) {
      try {
        _sendJson({'type': 'stop'});
        await _ws!.close(WebSocketStatus.normalClosure, 'user_disconnect');
      } catch (_) {}
    }
    await _wsSub?.cancel();
    _wsSub = null;
    _ws = null;
    phase = ConnectionPhase.disconnected;
    rttMs = 0;
    if (!silent) {
      notifyListeners();
    }
  }

  void _handleDisconnect() {
    _stopTimers();
    _rawVx = 0.0;
    _rawVy = 0.0;
    _rawWz = 0.0;
    _zeroFlushRemaining = 0;
    _wsSub?.cancel();
    _wsSub = null;
    _ws = null;
    phase = ConnectionPhase.disconnected;
    rttMs = 0;
    notifyListeners();
  }

  void _startTimers() {
    _stopTimers();
    // 30 Hz control stream while sticks active (or flushing stop frames)
    _controlTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      if (!isConnected) return;
      final active = _rawVx != 0.0 || _rawVy != 0.0 || _rawWz != 0.0;
      if (active) {
        _zeroFlushRemaining = 3;
        _sendControlNow();
      } else if (_zeroFlushRemaining > 0) {
        _zeroFlushRemaining--;
        _sendControlNow();
      }
    });

    // 1 Hz RTT ping heartbeat
    _pingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (isConnected) {
        _sendPing();
      }
    });
  }

  void _stopTimers() {
    _controlTimer?.cancel();
    _controlTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  void _onMessage(dynamic raw) {
    if (raw is! String) return;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final type = data['type'] as String?;
      if (type == 'pong') {
        final ts = (data['ts'] as num?)?.toInt() ?? 0;
        if (ts > 0) {
          rttMs = (DateTime.now().millisecondsSinceEpoch - ts).clamp(0, 9999);
          notifyListeners();
        }
      } else if (type == 'hello') {
        robotName = (data['name'] as String?) ?? robotName;
        limits = ControlLimits.fromJson(data['limits'] as Map<String, dynamic>?);
        notifyListeners();
      } else if (type == 'telemetry') {
        telemetry = RobotTelemetry.fromJson(data);
        if (data['limits'] is Map<String, dynamic>) {
          limits = ControlLimits.fromJson(data['limits'] as Map<String, dynamic>);
        }
        notifyListeners();
      } else if (type == 'motor_status') {
        motorStatus = MotorStatusReport.fromJson(data);
        checkingMotors = false;
        notifyListeners();
      } else if (type == 'logs') {
        final rawEntries = (data['entries'] as List?) ?? const [];
        logEntries = rawEntries
            .map((e) => LogEntry.fromJson(e as Map<String, dynamic>))
            .toList();
        loadingLogs = false;
        notifyListeners();
      } else if (type == 'kicked') {
        errorMessage = '已被其他手机接管控制';
        _handleDisconnect();
      }
    } catch (_) {}
  }

  void _sendJson(Map<String, dynamic> map) {
    final ws = _ws;
    if (ws == null || ws.readyState != WebSocket.open) return;
    try {
      ws.add(jsonEncode(map));
    } catch (_) {}
  }

  void _sendPing() {
    _sendJson({
      'type': 'ping',
      'ts': DateTime.now().millisecondsSinceEpoch,
    });
  }

  void _sendControlNow() {
    _seq++;
    _sendJson({
      'type': 'control',
      'vx': double.parse(scaledVx.toStringAsFixed(3)),
      'vy': double.parse(scaledVy.toStringAsFixed(3)),
      'wz': double.parse(scaledWz.toStringAsFixed(3)),
      'seq': _seq,
    });
  }

  /// Update move stick: x in [-1, 1] (+ right in screen coords), y in [-1, 1] (+ down in screen coords).
  /// Converted to robot coordinates: vx (+ forward = stick up), vy (+ left = stick left).
  void setMoveStick(double screenX, double screenY) {
    final nextVx = (-screenY).clamp(-1.0, 1.0);
    final nextVy = (-screenX).clamp(-1.0, 1.0);
    final wasZero = _rawVx == 0.0 && _rawVy == 0.0;
    final isZero = nextVx == 0.0 && nextVy == 0.0;
    _rawVx = nextVx;
    _rawVy = nextVy;
    if (isConnected && (isZero != wasZero)) {
      if (isZero) _zeroFlushRemaining = 3;
      _sendControlNow();
    }
    notifyListeners();
  }

  /// Update turn stick: screenX in [-1, 1] (+ right in screen coords).
  /// Converted to robot yaw rate: +wz = CCW left turn (stick left), -wz = CW right turn (stick right).
  void setTurnStick(double screenX) {
    final nextWz = (-screenX).clamp(-1.0, 1.0);
    final wasZero = _rawWz == 0.0;
    final isZero = nextWz == 0.0;
    _rawWz = nextWz;
    if (isConnected && (isZero != wasZero)) {
      if (isZero) _zeroFlushRemaining = 3;
      _sendControlNow();
    }
    notifyListeners();
  }

  void sendButton(String name) {
    if (!isConnected) return;
    _rawVx = 0.0;
    _rawVy = 0.0;
    _rawWz = 0.0;
    _sendJson({'type': 'button', 'name': name});
    notifyListeners();
  }

  void sendEstop() {
    _rawVx = 0.0;
    _rawVy = 0.0;
    _rawWz = 0.0;
    _zeroFlushRemaining = 0;
    if (isConnected) {
      _sendJson({'type': 'estop'});
    }
    notifyListeners();
  }

  void requestMotorCheck() {
    if (!isConnected) return;
    checkingMotors = true;
    notifyListeners();
    _sendJson({'type': 'check_motors'});
  }

  void requestLogs({int limit = 120}) {
    if (!isConnected) return;
    loadingLogs = true;
    notifyListeners();
    _sendJson({'type': 'get_logs', 'limit': limit});
  }

  void onAppBackgrounded() {
    _rawVx = 0.0;
    _rawVy = 0.0;
    _rawWz = 0.0;
    if (isConnected) {
      _sendJson({'type': 'stop'});
    }
    notifyListeners();
  }

  /// Discover RoboParty RPO robots on the local Wi-Fi subnet via UDP broadcast + direct probe.
  Future<List<DiscoveredRobot>> discoverRobots({
    Duration timeout = const Duration(milliseconds: 2500),
  }) async {
    final found = <String, DiscoveredRobot>{};
    try {
      await _platform.invokeMethod('acquireMulticastLock');
    } catch (_) {}

    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      final payload = utf8.encode('ROBOPARTY_DISCOVER');
      final targets = <InternetAddress>{
        InternetAddress('255.255.255.255'),
      };

      // Add subnet broadcast addresses for all active IPv4 Wi-Fi interfaces
      try {
        final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
        for (final iface in ifaces) {
          for (final addr in iface.addresses) {
            final parts = addr.address.split('.');
            if (parts.length == 4) {
              targets.add(InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'));
            }
          }
        }
      } catch (_) {}

      // Also probe last-known host directly in case router blocks broadcast
      final lastAddr = InternetAddress.tryParse(host);
      if (lastAddr != null) {
        targets.add(lastAddr);
      }

      final completer = Completer<void>();
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket?.receive();
        if (dg == null) return;
        try {
          final json = jsonDecode(utf8.decode(dg.data)) as Map<String, dynamic>;
          if (json['type'] == 'discover_reply') {
            final ip = (json['ip'] as String?) ?? dg.address.address;
            found[ip] = DiscoveredRobot(
              name: (json['name'] as String?) ?? 'RoboParty RPO',
              ip: ip,
              wsPort: (json['ws_port'] as int?) ?? 8765,
              hostname: (json['hostname'] as String?) ?? 'rdk-x5',
            );
          }
        } catch (_) {}
      });

      // Send 3 bursts 300ms apart for reliability over congested Wi-Fi
      for (int burst = 0; burst < 3; burst++) {
        for (final target in targets) {
          try {
            socket.send(payload, target, discoveryPort);
          } catch (_) {}
        }
        if (burst < 2) {
          await Future.delayed(const Duration(milliseconds: 300));
        }
      }

      Timer(timeout, () {
        if (!completer.isCompleted) completer.complete();
      });
      await completer.future;
      await sub.cancel();
    } catch (_) {
      // Ignore socket errors when Wi-Fi offline
    } finally {
      socket?.close();
      try {
        await _platform.invokeMethod('releaseMulticastLock');
      } catch (_) {}
    }
    return found.values.toList();
  }

  @override
  void dispose() {
    disconnect(silent: true);
    super.dispose();
  }
}
