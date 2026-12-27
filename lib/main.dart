import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chat/chat_controller.dart';
import 'chat/chat_repository.dart';
import 'chat/chat_screen.dart';
import 'chat/quick_panel.dart';
import 'core/device_metrics.dart';
import 'core/model_spec.dart';
import 'core/model_store.dart';
import 'engine/litert_lm_inference_engine.dart';
import 'spike/spike_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final deviceMetrics = DeviceMetricsService();
  final modelStore = ModelStore(
    spec: ModelSpec.gemma4E2bIt,
    deviceMetrics: deviceMetrics,
  );
  final engine = LiteRtLmInferenceEngine();
  final spikeController = SpikeController(
    spec: ModelSpec.gemma4E2bIt,
    engine: engine,
    modelStore: modelStore,
    deviceMetrics: deviceMetrics,
  );
  spikeController.initialize();

  final chatRepository = DriftChatRepository();
  final chatController = ChatController(
    repository: chatRepository,
    engine: engine,
    modelStore: modelStore,
    spec: ModelSpec.gemma4E2bIt,
  );
  chatController.initialize();

  runApp(
    ZephyrApp(
      chatController: chatController,
      spikeController: spikeController,
    ),
  );
}

class ZephyrApp extends StatefulWidget {
  const ZephyrApp({
    super.key,
    required this.chatController,
    required this.spikeController,
  });

  final ChatController chatController;
  final SpikeController spikeController;

  @override
  State<ZephyrApp> createState() => _ZephyrAppState();
}

class _ZephyrAppState extends State<ZephyrApp> {
  static const EventChannel _quickPanelChannel =
      EventChannel('com.zephyr.app/quick_panel');

  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<dynamic>? _quickPanelSub;
  bool _isQuickPanelOpen = false;

  @override
  void initState() {
    super.initState();
    _quickPanelSub = _quickPanelChannel.receiveBroadcastStream().listen(
      (event) {
        if (event == 'openQuickPanel') {
          _openQuickPanel();
        }
      },
      onError: (_) {
        // Ignore on platforms/tests without native quick panel channel.
      },
    );
  }

  void _openQuickPanel() {
    final navContext = _navigatorKey.currentContext;
    if (navContext == null || _isQuickPanelOpen) return;
    _isQuickPanelOpen = true;
    QuickPanelSheet.show(
      navContext,
      controller: widget.chatController,
      onExpandToFullChat: () {
        // Already on full ChatScreen underneath the modal sheet.
      },
    ).whenComplete(() {
      _isQuickPanelOpen = false;
    });
  }

  @override
  void dispose() {
    _quickPanelSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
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
      home: ChatScreen(
        chatController: widget.chatController,
        spikeController: widget.spikeController,
      ),
    );
  }
}
