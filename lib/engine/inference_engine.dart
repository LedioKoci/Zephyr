import 'dart:async';

enum InferenceBackend {
  gpu,
  cpu;

  String get label => this == InferenceBackend.gpu ? 'GPU (Metal)' : 'CPU';
}

class InferenceLoadResult {
  const InferenceLoadResult({
    required this.backend,
    required this.loadDuration,
    required this.contextTokens,
    required this.modelPath,
  });

  final InferenceBackend backend;
  final Duration loadDuration;
  final int contextTokens;
  final String modelPath;
}

class InferenceStreamStats {
  const InferenceStreamStats({
    required this.elapsed,
    required this.timeToFirstToken,
    required this.approxTokens,
    required this.tokensPerSecond,
    required this.stoppedByUser,
  });

  final Duration elapsed;
  final Duration? timeToFirstToken;
  final int approxTokens;
  final double tokensPerSecond;
  final bool stoppedByUser;
}

class InferenceChunk {
  const InferenceChunk({
    required this.text,
    this.isDone = false,
    this.stats,
  });

  final String text;
  final bool isDone;
  final InferenceStreamStats? stats;
}

/// Swappable abstraction over the native on-device LLM runtime.
///
/// The rest of the app depends only on this interface so `flutter_edge_ai`
/// can be replaced by a direct Swift LiteRT-LM bridge later without changing
/// UI or persistence code.
abstract class InferenceEngine {
  bool get isLoaded;
  InferenceBackend? get activeBackend;
  Duration? get lastLoadDuration;

  Future<InferenceLoadResult> load({
    required String modelPath,
    required int contextTokens,
    InferenceBackend preferredBackend = InferenceBackend.gpu,
    bool supportImage = false,
  });

  Future<void> unload();

  /// Streams reply deltas for [prompt] in a fresh or provided session context.
  Stream<InferenceChunk> streamReply({
    required String prompt,
    String? systemInstruction,
    int? maxOutputTokens,
  });

  Future<void> stopGeneration();

  Future<int> estimateTokens(String text);
}
