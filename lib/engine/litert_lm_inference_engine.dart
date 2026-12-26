import 'dart:async';

import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';

import 'inference_engine.dart';

/// [InferenceEngine] backed by `flutter_edge_ai` + `flutter_edge_ai_litertlm`.
///
/// Registers local `.litertlm` files in place via `fromFile` so the 2.48 GB
/// model is never duplicated on disk.
class LiteRtLmInferenceEngine implements InferenceEngine {
  bool _initialized = false;
  InferenceModel? _model;
  InferenceModelSession? _activeSession;
  InferenceBackend? _activeBackend;
  Duration? _lastLoadDuration;
  String? _loadedModelPath;
  bool _stopRequested = false;

  @override
  bool get isLoaded => _model != null;

  @override
  InferenceBackend? get activeBackend => _activeBackend;

  @override
  Duration? get lastLoadDuration => _lastLoadDuration;

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await FlutterEdgeAi.initialize(
      inferenceEngines: const [LiteRtLmEngine()],
    );
    _initialized = true;
  }

  PreferredBackend _mapBackend(InferenceBackend backend) {
    return backend == InferenceBackend.gpu
        ? PreferredBackend.gpu
        : PreferredBackend.cpu;
  }

  @override
  Future<InferenceLoadResult> load({
    required String modelPath,
    required int contextTokens,
    InferenceBackend preferredBackend = InferenceBackend.gpu,
    bool supportImage = false,
  }) async {
    await _ensureInitialized();
    await unload();

    final stopwatch = Stopwatch()..start();

    if (_loadedModelPath != modelPath) {
      await FlutterEdgeAi.installModel(
        modelType: ModelType.gemma4,
        fileType: ModelFileType.litertlm,
      ).fromFile(modelPath).install();
      _loadedModelPath = modelPath;
    }

    final model = await FlutterEdgeAi.getActiveModel(
      maxTokens: contextTokens,
      preferredBackend: _mapBackend(preferredBackend),
      supportImage: supportImage,
    );

    stopwatch.stop();
    _model = model;
    _activeBackend = preferredBackend;
    _lastLoadDuration = stopwatch.elapsed;

    return InferenceLoadResult(
      backend: preferredBackend,
      loadDuration: stopwatch.elapsed,
      contextTokens: contextTokens,
      modelPath: modelPath,
    );
  }

  @override
  Future<void> unload() async {
    final session = _activeSession;
    _activeSession = null;
    if (session != null) {
      try {
        await session.stopGeneration();
      } catch (_) {}
      try {
        await session.close();
      } catch (_) {}
    }

    final model = _model;
    _model = null;
    _activeBackend = null;
    if (model != null) {
      try {
        await model.close();
      } catch (_) {}
    }
  }

  @override
  Stream<InferenceChunk> streamReply({
    required String prompt,
    String? systemInstruction,
    int? maxOutputTokens,
  }) async* {
    final model = _model;
    if (model == null) {
      throw StateError('Model is not loaded.');
    }

    _stopRequested = false;
    final session = await model.openSession(
      systemInstruction: systemInstruction,
      maxOutputTokens: maxOutputTokens,
    );
    _activeSession = session;

    final stopwatch = Stopwatch()..start();
    Duration? ttft;
    final buffer = StringBuffer();
    var chunkCount = 0;

    try {
      await session.addQueryChunk(Message(text: prompt, isUser: true));

      await for (final delta in session.getResponseAsync()) {
        if (_stopRequested) break;
        if (delta.isEmpty) continue;
        ttft ??= stopwatch.elapsed;
        buffer.write(delta);
        chunkCount++;
        yield InferenceChunk(text: delta);
      }

      stopwatch.stop();

      // Use the engine's tokenizer for accurate token count when available,
      // falling back to chunk count (≈1 token per streamed piece on LiteRT-LM).
      var approxTokens = chunkCount;
      final fullText = buffer.toString();
      if (fullText.isNotEmpty) {
        try {
          final counted = await session.sizeInTokens(fullText);
          if (counted > 0) approxTokens = counted;
        } catch (_) {}
      }

      final decodeMs = (stopwatch.elapsedMilliseconds - (ttft?.inMilliseconds ?? 0))
          .clamp(1, 3600000);
      final tps = approxTokens / (decodeMs / 1000.0);

      yield InferenceChunk(
        text: '',
        isDone: true,
        stats: InferenceStreamStats(
          elapsed: stopwatch.elapsed,
          timeToFirstToken: ttft,
          approxTokens: approxTokens,
          tokensPerSecond: tps,
          stoppedByUser: _stopRequested,
        ),
      );
    } finally {
      if (identical(_activeSession, session)) {
        _activeSession = null;
      }
      try {
        await session.close();
      } catch (_) {}
    }
  }

  @override
  Future<void> stopGeneration() async {
    _stopRequested = true;
    final session = _activeSession;
    if (session != null) {
      try {
        await session.stopGeneration();
      } catch (_) {}
    }
  }

  @override
  Future<int> estimateTokens(String text) async {
    final model = _model;
    if (model == null) return (text.length / 4).ceil();
    final session = await model.openSession();
    try {
      return await session.sizeInTokens(text);
    } finally {
      await session.close();
    }
  }
}
