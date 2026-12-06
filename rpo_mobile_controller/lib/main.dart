import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/controller_screen.dart';
import 'services/robot_client.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  final client = RobotClient();
  await client.init();
  runApp(RpoControllerApp(client: client));
}

class RpoControllerApp extends StatefulWidget {
  const RpoControllerApp({super.key, required this.client});

  final RobotClient client;

  @override
  State<RpoControllerApp> createState() => _RpoControllerAppState();
}

class _RpoControllerAppState extends State<RpoControllerApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.client.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Safety failsafe: immediately send zero-velocity stop if phone sleeps or switches apps
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      widget.client.onAppBackgrounded();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RoboParty RPO 遥控器',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0A0F1A),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF38BDF8),
          secondary: Color(0xFF2CE5A7),
          error: Color(0xFFDC2626),
        ),
      ),
      home: ControllerScreen(client: widget.client),
    );
  }
}
