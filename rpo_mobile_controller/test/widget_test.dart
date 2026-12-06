import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rpo_controller/main.dart';
import 'package:rpo_controller/services/robot_client.dart';

void main() {
  testWidgets('RPO landscape controller, Motor Status dialog, and Log Viewer dialog render cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = RobotClient();
    await tester.pumpWidget(RpoControllerApp(client: client));
    await tester.pumpAndSettle();

    expect(find.text('移动控制'), findsOneWidget);
    expect(find.text('转向控制'), findsOneWidget);
    expect(find.text('急停失能'), findsOneWidget);
    expect(find.text('电机检测'), findsOneWidget);
    expect(find.text('显示日志'), findsOneWidget);
    expect(find.text('1.使能电机'), findsOneWidget);
    expect(find.text('2.站立复位'), findsOneWidget);
    expect(find.text('3.启动推理'), findsOneWidget);
    expect(find.text('行走模式'), findsOneWidget);
    expect(find.text('站立/起身'), findsOneWidget);
    expect(find.text('后空翻'), findsOneWidget);
    expect(find.text('舞蹈1·胜利舞'), findsOneWidget);
    expect(find.text('舞蹈2·街舞'), findsOneWidget);
    expect(find.text('舞蹈3·拉丁舞'), findsOneWidget);

    // Open Motor Status Dialog
    await tester.tap(find.text('电机检测'));
    await tester.pumpAndSettle();
    expect(find.text('23 关节电机检测'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // Open Live Log Viewer Dialog
    await tester.tap(find.text('显示日志'));
    await tester.pumpAndSettle();
    expect(find.text('实时日志'), findsOneWidget);
    expect(find.text('仅告警/错误'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // Toggle speed gear & stick swap
    await tester.tap(find.text('标准 75%'));
    await tester.pump();
    expect(find.text('全速 100%'), findsOneWidget);

    await tester.tap(find.text('左移右转'));
    await tester.pump();
    expect(find.text('左转右移'), findsOneWidget);

    // Open Wi-Fi connect & scan dialog
    await tester.tap(find.textContaining('未连接'));
    await tester.pumpAndSettle();
    expect(find.text('Wi-Fi 连接 RoboParty RPO'), findsOneWidget);
    expect(find.text('自动扫描局域网'), findsOneWidget);
  });
}
