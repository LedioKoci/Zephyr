import 'package:flutter/material.dart';

import 'core/device_metrics.dart';
import 'core/model_spec.dart';
import 'core/model_store.dart';
import 'engine/litert_lm_inference_engine.dart';
import 'spike/spike_controller.dart';
import 'spike/spike_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final deviceMetrics = DeviceMetricsService();
  final modelStore = ModelStore(
    spec: ModelSpec.gemma4E2bIt,
    deviceMetrics: deviceMetrics,
  );
  final engine = LiteRtLmInferenceEngine();
  final controller = SpikeController(
    spec: ModelSpec.gemma4E2bIt,
    engine: engine,
    modelStore: modelStore,
    deviceMetrics: deviceMetrics,
  );
  controller.initialize();

  runApp(ZephyrApp(controller: controller));
}

class ZephyrApp extends StatelessWidget {
  const ZephyrApp({super.key, required this.controller});

  final SpikeController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Zephyr',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3A5A8C)),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF5C82BE),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: SpikeScreen(controller: controller),
    );
  }
}
