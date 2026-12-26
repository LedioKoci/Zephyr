import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/device_metrics.dart';
import '../core/model_spec.dart';
import '../core/model_store.dart';
import '../engine/inference_engine.dart';

class SoakCycleResult {
  const SoakCycleResult({
    required this.cycle,
    required this.elapsedFromStart,
    required this.tokensPerSecond,
    required this.ttft,
    required this.memoryMb,
    required this.thermalState,
  });

  final int cycle;
  final Duration elapsedFromStart;
  final double tokensPerSecond;
  final Duration? ttft;
  final double memoryMb;
  final ThermalState thermalState;
}

class SpikeController extends ChangeNotifier {
  SpikeController({
    required this.spec,
    required this.engine,
    required this.modelStore,
    required this.deviceMetrics,
  });

  final ModelSpec spec;
  final InferenceEngine engine;
  final ModelStore modelStore;
  final DeviceMetricsService deviceMetrics;

  DeviceInfo? deviceInfo;
  MemorySnapshot? latestMemory;
  double peakMemoryMb = 0;
  ThermalState worstThermalState = ThermalState.unknown;

  String? modelPath;
  bool isModelVerified = false;
  ModelDownloadProgress downloadProgress = const ModelDownloadProgress(
    phase: ModelDownloadPhase.idle,
  );

  InferenceBackend selectedBackend = InferenceBackend.gpu;
  bool supportImage = false;
  bool isLoadingModel = false;
  Duration? lastLoadDuration;

  bool isGenerating = false;
  String streamedReply = '';
  InferenceStreamStats? lastStats;
  String? statusMessage;
  String? errorMessage;

  // 10-minute sustained stress/heat test state.
  static const Duration soakTargetDuration = Duration(minutes: 10);
  static const List<String> _soakPrompts = [
    'In 3 short sentences, explain why the sky looks blue during the day.',
    'Give 4 practical tips for packing light for a weekend trip.',
    'Explain the difference between a virus and a bacterium in plain language.',
    'Write a calm 3-line morning checklist to start a focused day.',
  ];

  bool isSoakRunning = false;
  Duration soakElapsed = Duration.zero;
  final List<SoakCycleResult> soakResults = [];
  bool _soakStopRequested = false;

  StreamSubscription<SystemEvent>? _systemSub;
  StreamSubscription<ModelDownloadProgress>? _downloadSub;
  Timer? _telemetryTimer;

  Future<void> initialize() async {
    await refreshDeviceAndModel();
    _systemSub = deviceMetrics.systemEvents.listen(_handleSystemEvent);
    _telemetryTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => refreshTelemetry(),
    );
  }

  Future<void> refreshDeviceAndModel() async {
    deviceInfo = await deviceMetrics.getDeviceInfo();
    if (deviceInfo != null) {
      _recordTelemetry(
        deviceInfo!.memoryFootprintMb,
        deviceInfo!.thermalState,
      );
    }

    final existing = await modelStore.findExistingModel();
    if (existing != null) {
      modelPath = existing.path;
      isModelVerified = await modelStore.isVerified(existing);
      downloadProgress = ModelDownloadProgress(
        phase: ModelDownloadPhase.ready,
        receivedBytes: await existing.length(),
        totalBytes: spec.sizeBytes,
        message: isModelVerified
            ? 'Model ready and checksum verified.'
            : 'Model file found (tap Verify to confirm checksum).',
      );
    } else {
      final partial = await modelStore.partialBytes();
      if (partial > 0) {
        downloadProgress = ModelDownloadProgress(
          phase: ModelDownloadPhase.paused,
          receivedBytes: partial,
          totalBytes: spec.sizeBytes,
          message:
              'Partial download found (${(partial / 1000000).toStringAsFixed(0)} MB). Tap Resume.',
        );
      }
    }
    notifyListeners();
  }

  Future<void> refreshTelemetry() async {
    final snap = await deviceMetrics.getMemoryAndThermal();
    if (snap == null) return;
    latestMemory = snap;
    _recordTelemetry(snap.memoryFootprintMb, snap.thermalState);
    notifyListeners();
  }

  void _recordTelemetry(double memoryMb, ThermalState thermal) {
    if (memoryMb > peakMemoryMb) {
      peakMemoryMb = memoryMb;
    }
    if (_thermalRank(thermal) > _thermalRank(worstThermalState)) {
      worstThermalState = thermal;
    }
  }

  int _thermalRank(ThermalState state) {
    switch (state) {
      case ThermalState.unknown:
        return 0;
      case ThermalState.nominal:
        return 1;
      case ThermalState.fair:
        return 2;
      case ThermalState.serious:
        return 3;
      case ThermalState.critical:
        return 4;
    }
  }

  Future<void> _handleSystemEvent(SystemEvent event) async {
    if (event is MemoryWarningEvent) {
      statusMessage = 'iOS memory warning received — unloading model.';
      await stopGeneration();
      await engine.unload();
      notifyListeners();
    } else if (event is ThermalStateChangedEvent) {
      _recordTelemetry(latestMemory?.memoryFootprintMb ?? 0, event.state);
      notifyListeners();
    }
  }

  void setBackend(InferenceBackend backend) {
    if (selectedBackend == backend) return;
    selectedBackend = backend;
    notifyListeners();
  }

  void setSupportImage(bool value) {
    if (supportImage == value) return;
    supportImage = value;
    notifyListeners();
  }

  Future<void> startOrResumeDownload() async {
    if (modelStore.isDownloading) return;
    errorMessage = null;
    await _downloadSub?.cancel();
    _downloadSub = modelStore.downloadAndVerify().listen(
      (progress) async {
        downloadProgress = progress;
        if (progress.phase == ModelDownloadPhase.ready) {
          final existing = await modelStore.findExistingModel();
          modelPath = existing?.path;
          isModelVerified = existing != null && await modelStore.isVerified(existing);
        }
        notifyListeners();
      },
      onError: (Object err) {
        errorMessage = '$err';
        notifyListeners();
      },
    );
  }

  void pauseDownload() {
    modelStore.pause();
    notifyListeners();
  }

  Future<void> deleteModel() async {
    await stopGeneration();
    await engine.unload();
    await modelStore.deleteModelAndPartial();
    modelPath = null;
    isModelVerified = false;
    lastLoadDuration = null;
    downloadProgress = const ModelDownloadProgress(
      phase: ModelDownloadPhase.idle,
    );
    statusMessage = 'Model deleted.';
    notifyListeners();
  }

  Future<void> loadModel() async {
    final path = modelPath;
    if (path == null) {
      errorMessage = 'Download or sideload the model first.';
      notifyListeners();
      return;
    }

    errorMessage = null;
    statusMessage = 'Loading model on ${selectedBackend.label}…';
    isLoadingModel = true;
    notifyListeners();

    try {
      final result = await engine.load(
        modelPath: path,
        contextTokens: spec.defaultContextTokens,
        preferredBackend: selectedBackend,
        supportImage: supportImage,
      );
      lastLoadDuration = result.loadDuration;
      statusMessage =
          'Loaded on ${result.backend.label} in '
          '${(result.loadDuration.inMilliseconds / 1000).toStringAsFixed(2)}s.';
      await refreshTelemetry();
    } catch (e) {
      errorMessage = 'Failed to load model: $e';
      statusMessage = null;
    } finally {
      isLoadingModel = false;
      notifyListeners();
    }
  }

  Future<void> unloadModel() async {
    await stopGeneration();
    await engine.unload();
    statusMessage = 'Model unloaded.';
    await refreshTelemetry();
    notifyListeners();
  }

  Future<void> sendPrompt(String prompt) async {
    if (!engine.isLoaded || isGenerating || prompt.trim().isEmpty) return;

    errorMessage = null;
    streamedReply = '';
    lastStats = null;
    isGenerating = true;
    notifyListeners();

    try {
      await for (final chunk in engine.streamReply(
        prompt: prompt.trim(),
        systemInstruction:
            'You are Zephyr, a concise offline AI assistant. Reply briefly and accurately.',
        maxOutputTokens: 256,
      )) {
        if (chunk.isDone) {
          lastStats = chunk.stats;
        } else {
          streamedReply += chunk.text;
          notifyListeners();
        }
      }
      await refreshTelemetry();
    } catch (e) {
      errorMessage = 'Generation failed: $e';
    } finally {
      isGenerating = false;
      notifyListeners();
    }
  }

  Future<void> stopGeneration() async {
    _soakStopRequested = true;
    await engine.stopGeneration();
  }

  Future<void> startSoakTest() async {
    if (!engine.isLoaded || isSoakRunning || isGenerating) return;

    errorMessage = null;
    soakResults.clear();
    soakElapsed = Duration.zero;
    _soakStopRequested = false;
    isSoakRunning = true;
    notifyListeners();

    final overallWatch = Stopwatch()..start();
    var cycle = 0;

    try {
      while (!_soakStopRequested &&
          overallWatch.elapsed < soakTargetDuration) {
        cycle++;
        final prompt = _soakPrompts[(cycle - 1) % _soakPrompts.length];
        statusMessage =
            '10-min test: cycle $cycle (${_formatDuration(overallWatch.elapsed)} / 10:00)';
        await sendPrompt(prompt);
        soakElapsed = overallWatch.elapsed;

        final stats = lastStats;
        final mem = await deviceMetrics.getMemoryAndThermal();
        final memMb = mem?.memoryFootprintMb ?? latestMemory?.memoryFootprintMb ?? 0;
        final thermal = mem?.thermalState ?? latestMemory?.thermalState ?? ThermalState.unknown;
        _recordTelemetry(memMb, thermal);

        if (stats != null && !stats.stoppedByUser) {
          soakResults.add(
            SoakCycleResult(
              cycle: cycle,
              elapsedFromStart: soakElapsed,
              tokensPerSecond: stats.tokensPerSecond,
              ttft: stats.timeToFirstToken,
              memoryMb: memMb,
              thermalState: thermal,
            ),
          );
        }
        notifyListeners();
      }
      overallWatch.stop();
      soakElapsed = overallWatch.elapsed;
      statusMessage = _soakStopRequested
          ? '10-min test stopped after ${_formatDuration(soakElapsed)}.'
          : '10-min test complete (${soakResults.length} cycles).';
    } finally {
      isSoakRunning = false;
      notifyListeners();
    }
  }

  void stopSoakTest() {
    _soakStopRequested = true;
    engine.stopGeneration();
    notifyListeners();
  }

  String buildBenchmarkReport() {
    final buf = StringBuffer();
    buf.writeln('Zephyr Milestone 1 Spike Report');
    buf.writeln('Model: ${spec.displayName} (${spec.fileName})');
    if (deviceInfo != null) {
      buf.writeln(
        'Device: ${deviceInfo!.deviceModel} | iOS ${deviceInfo!.osVersion} | '
        'RAM ${deviceInfo!.physicalMemoryGb.toStringAsFixed(1)} GB',
      );
    }
    buf.writeln(
      'Backend: ${(engine.activeBackend ?? selectedBackend).label} | '
      'Context: ${spec.defaultContextTokens} | Vision: $supportImage',
    );
    if (lastLoadDuration != null) {
      buf.writeln(
        'Load time: ${(lastLoadDuration!.inMilliseconds / 1000).toStringAsFixed(2)} s',
      );
    }
    if (lastStats != null) {
      buf.writeln(
        'Last run: ${lastStats!.tokensPerSecond.toStringAsFixed(1)} tok/s | '
        'TTFT ${lastStats!.timeToFirstToken?.inMilliseconds ?? 0} ms | '
        '${lastStats!.approxTokens} tokens',
      );
    }
    buf.writeln('Peak memory footprint: ${peakMemoryMb.toStringAsFixed(0)} MB');
    buf.writeln('Worst thermal state: ${worstThermalState.label}');
    if (soakResults.isNotEmpty) {
      final tpsList = soakResults.map((r) => r.tokensPerSecond).toList()..sort();
      final avg = tpsList.reduce((a, b) => a + b) / tpsList.length;
      buf.writeln(
        '10-min soak (${_formatDuration(soakElapsed)}, ${soakResults.length} cycles): '
        'min ${tpsList.first.toStringAsFixed(1)} / avg ${avg.toStringAsFixed(1)} / '
        'max ${tpsList.last.toStringAsFixed(1)} tok/s',
      );
      final states = soakResults.map((r) => r.thermalState.name).toSet().join(', ');
      buf.writeln('Thermal states seen: $states');
    }
    return buf.toString();
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  void dispose() {
    _telemetryTimer?.cancel();
    _systemSub?.cancel();
    _downloadSub?.cancel();
    unawaited(engine.unload());
    super.dispose();
  }
}
