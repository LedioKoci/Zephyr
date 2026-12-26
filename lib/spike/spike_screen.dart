import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/device_metrics.dart';
import '../core/model_store.dart';
import '../engine/inference_engine.dart';
import 'spike_controller.dart';

class SpikeScreen extends StatefulWidget {
  const SpikeScreen({super.key, required this.controller});

  final SpikeController controller;

  @override
  State<SpikeScreen> createState() => _SpikeScreenState();
}

class _SpikeScreenState extends State<SpikeScreen> {
  late final TextEditingController _promptController;

  @override
  void initState() {
    super.initState();
    _promptController = TextEditingController(
      text: 'Explain in 3 short sentences how on-device AI protects privacy.',
    );
  }

  @override
  void dispose() {
    _promptController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final colorScheme = Theme.of(context).colorScheme;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Zephyr · Spike'),
            actions: [
              IconButton(
                tooltip: 'Copy benchmark report',
                icon: const Icon(Icons.copy_all_outlined),
                onPressed: () {
                  Clipboard.setData(
                    ClipboardData(text: c.buildBenchmarkReport()),
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Benchmark report copied.')),
                  );
                },
              ),
              IconButton(
                tooltip: 'Refresh device info',
                icon: const Icon(Icons.refresh),
                onPressed: c.refreshDeviceAndModel,
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              if (c.errorMessage != null)
                _BannerCard(
                  color: colorScheme.errorContainer,
                  foreground: colorScheme.onErrorContainer,
                  icon: Icons.error_outline,
                  text: c.errorMessage!,
                ),
              if (c.statusMessage != null)
                _BannerCard(
                  color: colorScheme.secondaryContainer,
                  foreground: colorScheme.onSecondaryContainer,
                  icon: Icons.info_outline,
                  text: c.statusMessage!,
                ),
              _DeviceCard(controller: c),
              const SizedBox(height: 12),
              _ModelCard(controller: c),
              const SizedBox(height: 12),
              _EngineCard(controller: c),
              const SizedBox(height: 12),
              _PromptCard(controller: c, promptController: _promptController),
              const SizedBox(height: 12),
              _SoakCard(controller: c),
            ],
          ),
        );
      },
    );
  }
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({
    required this.color,
    required this.foreground,
    required this.icon,
    required this.text,
  });

  final Color color;
  final Color foreground;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: foreground, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: foreground, fontSize: 13)),
          ),
        ],
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({required this.controller});
  final SpikeController controller;

  @override
  Widget build(BuildContext context) {
    final info = controller.deviceInfo;
    final memMb =
        controller.latestMemory?.memoryFootprintMb ?? info?.memoryFootprintMb ?? 0;
    final thermal =
        controller.latestMemory?.thermalState ?? info?.thermalState ?? ThermalState.unknown;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Device', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                if (info != null)
                  Chip(
                    label: Text(
                      info.isRecommendedDevice
                          ? '8 GB+ OK'
                          : info.isMinimumSupported
                          ? '6 GB+ (Caution)'
                          : 'Below 6 GB',
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (info == null)
              const Text('Device metrics available on iOS physical device.')
            else ...[
              _StatRow('Model', '${info.deviceModel} · iOS ${info.osVersion}'),
              _StatRow('RAM', '${info.physicalMemoryGb.toStringAsFixed(1)} GB'),
              _StatRow(
                'Free storage',
                '${info.availableDiskGb.toStringAsFixed(1)} GB',
              ),
              _StatRow(
                'Memory footprint',
                '${memMb.toStringAsFixed(0)} MB (peak ${controller.peakMemoryMb.toStringAsFixed(0)} MB)',
              ),
              _StatRow('Thermal state', thermal.label),
            ],
          ],
        ),
      ),
    );
  }
}

class _ModelCard extends StatelessWidget {
  const _ModelCard({required this.controller});
  final SpikeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.downloadProgress;
    final isDownloading = p.phase == ModelDownloadPhase.downloading;
    final isReady = p.phase == ModelDownloadPhase.ready;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Model', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              '${c.spec.displayName} · ${c.spec.sizeGb.toStringAsFixed(2)} GB · Excluded from iCloud backup',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (p.phase != ModelDownloadPhase.idle) ...[
              LinearProgressIndicator(
                value: p.phase == ModelDownloadPhase.checking ||
                        p.phase == ModelDownloadPhase.verifying
                    ? null
                    : p.fraction,
              ),
              const SizedBox(height: 6),
              Text(
                p.message ??
                    '${(p.receivedBytes / 1000000).toStringAsFixed(0)} / '
                        '${(p.totalBytes / 1000000).toStringAsFixed(0)} MB '
                        '(${(p.fraction * 100).toStringAsFixed(1)}%)'
                        '${p.bytesPerSecond > 0 ? ' · ${(p.bytesPerSecond / 1000000).toStringAsFixed(1)} MB/s' : ''}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!isReady && !isDownloading)
                  FilledButton.icon(
                    onPressed: c.startOrResumeDownload,
                    icon: const Icon(Icons.download),
                    label: Text(
                      p.phase == ModelDownloadPhase.paused ? 'Resume' : 'Download',
                    ),
                  ),
                if (isDownloading)
                  FilledButton.tonalIcon(
                    onPressed: c.pauseDownload,
                    icon: const Icon(Icons.pause),
                    label: const Text('Pause'),
                  ),
                if (isReady || p.phase == ModelDownloadPhase.paused)
                  OutlinedButton.icon(
                    onPressed: c.deleteModel,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EngineCard extends StatelessWidget {
  const _EngineCard({required this.controller});
  final SpikeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Engine', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                Text(
                  c.engine.isLoaded ? 'Loaded' : 'Unloaded',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ],
            ),
            const SizedBox(height: 10),
            SegmentedButton<InferenceBackend>(
              segments: const [
                ButtonSegment(
                  value: InferenceBackend.gpu,
                  label: Text('GPU (Metal)'),
                ),
                ButtonSegment(
                  value: InferenceBackend.cpu,
                  label: Text('CPU'),
                ),
              ],
              selected: {c.selectedBackend},
              onSelectionChanged: c.isLoadingModel
                  ? null
                  : (selection) => c.setBackend(selection.first),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Enable vision encoder'),
              subtitle: const Text('Off by default for baseline text benchmark'),
              value: c.supportImage,
              onChanged: c.isLoadingModel ? null : c.setSupportImage,
            ),
            if (c.lastLoadDuration != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Last load time: ${(c.lastLoadDuration!.inMilliseconds / 1000).toStringAsFixed(2)} s',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed:
                      c.modelPath == null || c.isLoadingModel || c.engine.isLoaded
                      ? null
                      : c.loadModel,
                  child: c.isLoadingModel
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Load Model'),
                ),
                OutlinedButton(
                  onPressed: c.engine.isLoaded ? c.unloadModel : null,
                  child: const Text('Unload'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PromptCard extends StatelessWidget {
  const _PromptCard({
    required this.controller,
    required this.promptController,
  });

  final SpikeController controller;
  final TextEditingController promptController;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final stats = c.lastStats;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Streaming Test', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            TextField(
              controller: promptController,
              maxLines: 3,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Prompt',
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: c.engine.isLoaded && !c.isGenerating && !c.isSoakRunning
                      ? () => c.sendPrompt(promptController.text)
                      : null,
                  icon: const Icon(Icons.send),
                  label: const Text('Send'),
                ),
                const SizedBox(width: 8),
                if (c.isGenerating)
                  FilledButton.tonalIcon(
                    onPressed: c.stopGeneration,
                    icon: const Icon(Icons.stop),
                    label: const Text('Stop'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(minHeight: 80),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: SelectableText(
                c.streamedReply.isEmpty
                    ? (c.isGenerating ? 'Thinking…' : 'Reply will stream here.')
                    : c.streamedReply,
              ),
            ),
            if (stats != null) ...[
              const SizedBox(height: 10),
              _StatRow(
                'Speed',
                '${stats.tokensPerSecond.toStringAsFixed(1)} tok/s',
              ),
              _StatRow(
                'Time to first token',
                '${stats.timeToFirstToken?.inMilliseconds ?? 0} ms',
              ),
              _StatRow(
                'Tokens / Elapsed',
                '${stats.approxTokens} tok · ${(stats.elapsed.inMilliseconds / 1000).toStringAsFixed(2)} s',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SoakCard extends StatelessWidget {
  const _SoakCard({required this.controller});
  final SpikeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '10-Minute Heat & Memory Test',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Repeatedly runs short prompts for 10 minutes to measure sustained speed, peak memory, and thermal throttling.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: c.engine.isLoaded && !c.isSoakRunning && !c.isGenerating
                      ? c.startSoakTest
                      : null,
                  icon: const Icon(Icons.local_fire_department_outlined),
                  label: const Text('Start 10-Min Test'),
                ),
                const SizedBox(width: 8),
                if (c.isSoakRunning)
                  OutlinedButton.icon(
                    onPressed: c.stopSoakTest,
                    icon: const Icon(Icons.stop),
                    label: const Text('Stop'),
                  ),
              ],
            ),
            if (c.soakResults.isNotEmpty) ...[
              const SizedBox(height: 12),
              _StatRow('Cycles completed', '${c.soakResults.length}'),
              _StatRow(
                'Peak memory',
                '${c.peakMemoryMb.toStringAsFixed(0)} MB',
              ),
              _StatRow('Worst thermal', c.worstThermalState.label),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const Spacer(),
          Text(
            value,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
