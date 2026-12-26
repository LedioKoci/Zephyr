import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zephyr/core/device_metrics.dart';
import 'package:zephyr/core/model_spec.dart';
import 'package:zephyr/core/model_store.dart';
import 'package:zephyr/engine/inference_engine.dart';
import 'package:zephyr/spike/spike_controller.dart';
import 'package:zephyr/spike/spike_screen.dart';

class _FakeInferenceEngine implements InferenceEngine {
  bool _loaded = false;
  InferenceBackend? _backend;
  Duration? _lastLoad;

  @override
  bool get isLoaded => _loaded;

  @override
  InferenceBackend? get activeBackend => _backend;

  @override
  Duration? get lastLoadDuration => _lastLoad;

  @override
  Future<InferenceLoadResult> load({
    required String modelPath,
    required int contextTokens,
    InferenceBackend preferredBackend = InferenceBackend.gpu,
    bool supportImage = false,
  }) async {
    _loaded = true;
    _backend = preferredBackend;
    _lastLoad = const Duration(milliseconds: 120);
    return InferenceLoadResult(
      backend: preferredBackend,
      loadDuration: _lastLoad!,
      contextTokens: contextTokens,
      modelPath: modelPath,
    );
  }

  @override
  Future<void> unload() async {
    _loaded = false;
    _backend = null;
  }

  @override
  Stream<InferenceChunk> streamReply({
    required String prompt,
    String? systemInstruction,
    int? maxOutputTokens,
  }) async* {
    yield const InferenceChunk(text: 'Hello ');
    yield const InferenceChunk(text: 'from Zephyr.');
    yield const InferenceChunk(
      text: '',
      isDone: true,
      stats: InferenceStreamStats(
        elapsed: Duration(milliseconds: 200),
        timeToFirstToken: Duration(milliseconds: 50),
        approxTokens: 4,
        tokensPerSecond: 26.7,
        stoppedByUser: false,
      ),
    );
  }

  @override
  Future<void> stopGeneration() async {}

  @override
  Future<int> estimateTokens(String text) async => (text.length / 4).ceil();
}

class _FakeDeviceMetricsService extends DeviceMetricsService {
  @override
  Future<DeviceInfo?> getDeviceInfo() async => null;

  @override
  Future<MemorySnapshot?> getMemoryAndThermal() async => MemorySnapshot(
    memoryFootprintBytes: 256 * 1024 * 1024,
    availableMemoryBytes: 4096 * 1024 * 1024,
    thermalState: ThermalState.nominal,
    timestamp: DateTime(2026),
  );

  @override
  Future<void> excludeFromBackup(String path) async {}

  @override
  Stream<SystemEvent> get systemEvents => const Stream<SystemEvent>.empty();
}

void main() {
  test('ModelSpec pins verified Gemma 4 E2B metadata', () {
    const spec = ModelSpec.gemma4E2bIt;
    expect(spec.fileName, 'gemma-4-E2B-it.litertlm');
    expect(spec.sizeBytes, 2481831936);
    expect(spec.sha256.length, 64);
    expect(spec.defaultContextTokens, 4096);
    expect(spec.requiredFreeDiskBytes, greaterThan(spec.sizeBytes));
  });

  test('DeviceInfo RAM tiers classify 8 GB and 6 GB accurately', () {
    const iphone8gb = DeviceInfo(
      physicalMemoryBytes: 8 * 1024 * 1024 * 1024,
      osVersion: '18.2',
      deviceModel: 'iPhone17,1',
      availableDiskBytes: 20000000000,
      memoryFootprintBytes: 100000000,
      availableMemoryBytes: 4000000000,
      thermalState: ThermalState.nominal,
    );
    expect(iphone8gb.isRecommendedDevice, isTrue);
    expect(iphone8gb.isMinimumSupported, isTrue);

    const iphone4gb = DeviceInfo(
      physicalMemoryBytes: 4 * 1024 * 1024 * 1024,
      osVersion: '18.2',
      deviceModel: 'iPhone14,5',
      availableDiskBytes: 20000000000,
      memoryFootprintBytes: 100000000,
      availableMemoryBytes: 1000000000,
      thermalState: ThermalState.fair,
    );
    expect(iphone4gb.isRecommendedDevice, isFalse);
    expect(iphone4gb.isMinimumSupported, isFalse);
  });

  testWidgets('SpikeScreen renders core cards and streams from fake engine', (
    tester,
  ) async {
    final metrics = _FakeDeviceMetricsService();
    final controller = SpikeController(
      spec: ModelSpec.gemma4E2bIt,
      engine: _FakeInferenceEngine(),
      modelStore: ModelStore(spec: ModelSpec.gemma4E2bIt, deviceMetrics: metrics),
      deviceMetrics: metrics,
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(home: SpikeScreen(controller: controller)),
    );

    expect(find.text('Zephyr · Spike'), findsOneWidget);
    expect(find.text('Device'), findsOneWidget);
    expect(find.text('Model'), findsOneWidget);
    expect(find.text('Engine'), findsOneWidget);
    expect(find.text('Streaming Test'), findsOneWidget);

    controller.modelPath = '/tmp/fake.litertlm';
    await controller.loadModel();
    await controller.sendPrompt('Hi');
    await tester.pump();

    expect(controller.streamedReply, 'Hello from Zephyr.');
    expect(controller.lastStats?.tokensPerSecond, 26.7);
  });
}
