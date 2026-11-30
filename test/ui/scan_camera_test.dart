import 'dart:async';

import 'package:bidradar/core/theme/app_theme.dart';
import 'package:bidradar/ui/scan/scan_page.dart';
import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A camera that opens at once and records what the page asks of it.
class FakeCameraPlatform extends CameraPlatform {
  var _nextId = 0;
  final created = <int>[];
  final initialized = <int>[];
  final disposed = <int>[];

  /// Never emits, like a camera without errors. An empty stream would make
  /// the controller's `first` fail.
  final _errors = StreamController<CameraErrorEvent>.broadcast();

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
    CameraDescription(
      name: 'back',
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 90,
    ),
  ];

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream.empty();

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings mediaSettings,
  ) async {
    created.add(++_nextId);
    return _nextId;
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        CameraInitializedEvent(
          cameraId,
          1920,
          1080,
          ExposureMode.auto,
          false,
          FocusMode.auto,
          false,
        ),
      );

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) => _errors.stream;

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async => initialized.add(cameraId);

  @override
  Widget buildPreview(int cameraId) => SizedBox(key: ValueKey(cameraId));

  @override
  Future<void> dispose(int cameraId) async => disposed.add(cameraId);
}

void main() {
  late FakeCameraPlatform camera;
  late CameraPlatform original;

  setUp(() {
    original = CameraPlatform.instance;
    camera = FakeCameraPlatform();
    CameraPlatform.instance = camera;
  });
  tearDown(() => CameraPlatform.instance = original);

  Future<void> openScan(WidgetTester tester) async {
    // Each test leaves the app in front again for the next one.
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: AppTheme.light(), home: const ScanPage()),
      ),
    );
    await tester.pump();
  }

  Future<void> moveTo(WidgetTester tester, AppLifecycleState state) async {
    tester.binding.handleAppLifecycleStateChanged(state);
    await tester.pump();
  }

  final preview = find.byType(CameraPreview);

  testWidgets('the camera starts when the page opens', (tester) async {
    await openScan(tester);
    expect(camera.created, [1]);
    expect(camera.initialized, [1]);
    expect(preview, findsOneWidget);
    expect(find.byTooltip('Take photo'), findsOneWidget);
  });

  for (final away in [AppLifecycleState.inactive, AppLifecycleState.paused]) {
    testWidgets('${away.name} releases the camera; resumed starts a new one', (
      tester,
    ) async {
      await openScan(tester);

      await moveTo(tester, away);
      expect(camera.disposed, [1]);
      expect(preview, findsNothing);

      await moveTo(tester, AppLifecycleState.resumed);
      expect(camera.created, [1, 2], reason: 'a fresh controller');
      expect(camera.initialized, [1, 2]);
      expect(camera.disposed, [1], reason: 'the new one stays open');
      expect(preview, findsOneWidget);
    });
  }

  testWidgets('going from inactive to paused releases it only once', (
    tester,
  ) async {
    await openScan(tester);
    await moveTo(tester, AppLifecycleState.inactive);
    await moveTo(tester, AppLifecycleState.hidden);
    await moveTo(tester, AppLifecycleState.paused);
    expect(camera.disposed, [1]);
    expect(camera.created, [1], reason: 'nothing starts in the background');
  });

  testWidgets('closing the page releases the camera', (tester) async {
    await openScan(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(camera.disposed, [1]);
  });
}
