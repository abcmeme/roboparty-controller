class ControlLimits {
  const ControlLimits({
    this.vxMin = -0.4,
    this.vxMax = 0.8,
    this.vyMax = 0.4,
    this.wzMax = 0.8,
  });

  final double vxMin;
  final double vxMax;
  final double vyMax;
  final double wzMax;

  factory ControlLimits.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ControlLimits();
    return ControlLimits(
      vxMin: (json['vx_min'] as num?)?.toDouble() ?? -0.4,
      vxMax: (json['vx_max'] as num?)?.toDouble() ?? 0.8,
      vyMax: (json['vy_max'] as num?)?.toDouble() ?? 0.4,
      wzMax: (json['wz_max'] as num?)?.toDouble() ?? 0.8,
    );
  }
}

class RobotTelemetry {
  const RobotTelemetry({
    this.backend = 'supermimic',
    this.subState = '',
    this.models = const ['walk', 'stand', 'getup', 'dance1', 'dance2', 'dance3', 'backflip'],
    this.rollDeg = 0.0,
    this.pitchDeg = 0.0,
    this.yawDeg = 0.0,
    this.angZ = 0.0,
    this.maxTau = 0.0,
    this.jointRateHz = 0.0,
    this.actionActive = false,
    this.imuAlive = false,
    this.motorsInitialized = false,
    this.motorsReset = false,
    this.inferenceRunning = false,
    this.inferenceOnline = false,
    this.activePolicy = 'standby',
    this.dpadUpPolicy = '',
    this.dpadDownPolicy = '',
    this.dpadLeftPolicy = '',
    this.dpadRightPolicy = '',
    this.startPolicy = '',
    this.cmdVx = 0.0,
    this.cmdVy = 0.0,
    this.cmdWz = 0.0,
    this.lastLog = '未连接机器人',
    this.lastWarn = '',
  });

  final String backend;
  final String subState;
  final List<String> models;
  final double rollDeg;
  final double pitchDeg;
  final double yawDeg;
  final double angZ;
  final double maxTau;
  final double jointRateHz;
  final bool actionActive;
  final bool imuAlive;
  final bool motorsInitialized;
  final bool motorsReset;
  final bool inferenceRunning;
  final bool inferenceOnline;
  final String activePolicy;
  final String dpadUpPolicy;
  final String dpadDownPolicy;
  final String dpadLeftPolicy;
  final String dpadRightPolicy;
  final String startPolicy;
  final double cmdVx;
  final double cmdVy;
  final double cmdWz;
  final String lastLog;
  final String lastWarn;

  factory RobotTelemetry.fromJson(Map<String, dynamic> json) {
    final rawModels = json['models'];
    final parsedModels = rawModels is List
        ? rawModels.map((e) => e.toString()).toList()
        : const <String>[];
    return RobotTelemetry(
      backend: (json['backend'] as String?) ?? 'inference',
      subState: (json['sub_state'] as String?) ?? '',
      models: parsedModels,
      rollDeg: (json['roll_deg'] as num?)?.toDouble() ?? 0.0,
      pitchDeg: (json['pitch_deg'] as num?)?.toDouble() ?? 0.0,
      yawDeg: (json['yaw_deg'] as num?)?.toDouble() ?? 0.0,
      angZ: (json['ang_z'] as num?)?.toDouble() ?? 0.0,
      maxTau: (json['max_tau'] as num?)?.toDouble() ?? 0.0,
      jointRateHz: (json['joint_rate_hz'] as num?)?.toDouble() ?? 0.0,
      actionActive: json['action_active'] == true,
      imuAlive: json['imu_alive'] == true,
      motorsInitialized: json['motors_initialized'] == true,
      motorsReset: json['motors_reset'] == true,
      inferenceRunning: json['inference_running'] == true,
      inferenceOnline: json['inference_online'] == true,
      activePolicy: (json['active_policy'] as String?) ?? 'walk',
      dpadUpPolicy: (json['dpad_up_policy'] as String?) ?? '',
      dpadDownPolicy: (json['dpad_down_policy'] as String?) ?? '',
      dpadLeftPolicy: (json['dpad_left_policy'] as String?) ?? '',
      dpadRightPolicy: (json['dpad_right_policy'] as String?) ?? '',
      startPolicy: (json['start_policy'] as String?) ?? '',
      cmdVx: (json['cmd_vx'] as num?)?.toDouble() ?? 0.0,
      cmdVy: (json['cmd_vy'] as num?)?.toDouble() ?? 0.0,
      cmdWz: (json['cmd_wz'] as num?)?.toDouble() ?? 0.0,
      lastLog: (json['last_log'] as String?) ?? '',
      lastWarn: (json['last_warn'] as String?) ?? '',
    );
  }
}

class CanBusInfo {
  const CanBusInfo({
    required this.name,
    required this.up,
    required this.state,
    required this.rxPackets,
    required this.txPackets,
    required this.busErrors,
  });

  final String name;
  final bool up;
  final String state;
  final int rxPackets;
  final int txPackets;
  final int busErrors;

  bool get isHealthy => up && state == 'ERROR-ACTIVE' && busErrors == 0;

  factory CanBusInfo.fromJson(Map<String, dynamic> json) {
    return CanBusInfo(
      name: (json['name'] as String?) ?? 'can?',
      up: json['up'] == true,
      state: (json['state'] as String?) ?? 'UNKNOWN',
      rxPackets: (json['rx_packets'] as num?)?.toInt() ?? 0,
      txPackets: (json['tx_packets'] as num?)?.toInt() ?? 0,
      busErrors: (json['bus_errors'] as num?)?.toInt() ?? 0,
    );
  }
}

class JointMotorInfo {
  const JointMotorInfo({
    required this.idx,
    required this.id,
    required this.can,
    required this.group,
    required this.zh,
    required this.en,
    required this.status,
    required this.note,
    this.qRad,
    this.qDeg,
    this.qd,
    this.tau,
  });

  final int idx;
  final int id;
  final String can;
  final String group;
  final String zh;
  final String en;
  final String status; // 'online' | 'offline' | 'standby'
  final String note;
  final double? qRad;
  final double? qDeg;
  final double? qd;
  final double? tau;

  factory JointMotorInfo.fromJson(Map<String, dynamic> json) {
    return JointMotorInfo(
      idx: (json['idx'] as num?)?.toInt() ?? 0,
      id: (json['id'] as num?)?.toInt() ?? 0,
      can: (json['can'] as String?) ?? '',
      group: (json['group'] as String?) ?? '',
      zh: (json['zh'] as String?) ?? '',
      en: (json['en'] as String?) ?? '',
      status: (json['status'] as String?) ?? 'standby',
      note: (json['note'] as String?) ?? '',
      qRad: (json['q_rad'] as num?)?.toDouble(),
      qDeg: (json['q_deg'] as num?)?.toDouble(),
      qd: (json['qd'] as num?)?.toDouble(),
      tau: (json['tau'] as num?)?.toDouble(),
    );
  }
}

class MotorStatusReport {
  const MotorStatusReport({
    required this.ts,
    required this.readOk,
    required this.readMsg,
    required this.motorsInitialized,
    required this.summary,
    required this.onlineCount,
    required this.offlineCount,
    required this.standbyCount,
    required this.hasJointSample,
    required this.canBuses,
    required this.joints,
    this.sampleAgeS,
  });

  final int ts;
  final bool readOk;
  final String readMsg;
  final bool motorsInitialized;
  final String summary;
  final int onlineCount;
  final int offlineCount;
  final int standbyCount;
  final bool hasJointSample;
  final double? sampleAgeS;
  final List<CanBusInfo> canBuses;
  final List<JointMotorInfo> joints;

  factory MotorStatusReport.fromJson(Map<String, dynamic> json) {
    final busesRaw = (json['can_buses'] as List?) ?? const [];
    final jointsRaw = (json['joints'] as List?) ?? const [];
    return MotorStatusReport(
      ts: (json['ts'] as num?)?.toInt() ?? 0,
      readOk: json['read_ok'] == true,
      readMsg: (json['read_msg'] as String?) ?? '',
      motorsInitialized: json['motors_initialized'] == true,
      summary: (json['summary'] as String?) ?? '',
      onlineCount: (json['online_count'] as num?)?.toInt() ?? 0,
      offlineCount: (json['offline_count'] as num?)?.toInt() ?? 0,
      standbyCount: (json['standby_count'] as num?)?.toInt() ?? 0,
      hasJointSample: json['has_joint_sample'] == true,
      sampleAgeS: (json['sample_age_s'] as num?)?.toDouble(),
      canBuses: busesRaw
          .map((e) => CanBusInfo.fromJson(e as Map<String, dynamic>))
          .toList(),
      joints: jointsRaw
          .map((e) => JointMotorInfo.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class LogEntry {
  const LogEntry({
    required this.source,
    required this.level,
    required this.text,
  });

  final String source; // 'inference' | 'joy' | 'wifi'
  final String level; // 'info' | 'ok' | 'warn' | 'error'
  final String text;

  factory LogEntry.fromJson(Map<String, dynamic> json) {
    return LogEntry(
      source: (json['source'] as String?) ?? 'inference',
      level: (json['level'] as String?) ?? 'info',
      text: (json['text'] as String?) ?? '',
    );
  }
}

class DiscoveredRobot {
  const DiscoveredRobot({
    required this.name,
    required this.ip,
    required this.wsPort,
    required this.hostname,
  });

  final String name;
  final String ip;
  final int wsPort;
  final String hostname;
}

enum ConnectionPhase { disconnected, connecting, connected }

enum SpeedGear {
  slow(0.45, '新手 45%'),
  standard(0.75, '标准 75%'),
  full(1.00, '全速 100%');

  const SpeedGear(this.scale, this.label);
  final double scale;
  final String label;
}
