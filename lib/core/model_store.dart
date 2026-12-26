import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'device_metrics.dart';
import 'model_spec.dart';

enum ModelDownloadPhase {
  idle,
  checking,
  downloading,
  paused,
  verifying,
  ready,
  error,
}

class ModelDownloadProgress {
  const ModelDownloadProgress({
    required this.phase,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.bytesPerSecond = 0,
    this.message,
  });

  final ModelDownloadPhase phase;
  final int receivedBytes;
  final int totalBytes;
  final double bytesPerSecond;
  final String? message;

  double get fraction {
    if (totalBytes <= 0) return 0;
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }
}

/// Manages persistent storage, resumable download, sideload discovery, and
/// SHA-256 verification for the on-device `.litertlm` model file.
///
/// The model is stored in `Application Support/Zephyr/models/` and flagged
/// `isExcludedFromBackup = true` so it persists across app rebuilds without
/// filling iCloud backups.
class ModelStore {
  ModelStore({
    required this.spec,
    required this._deviceMetrics,
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

  final ModelSpec spec;
  final DeviceMetricsService _deviceMetrics;
  final http.Client _httpClient;

  bool _pauseRequested = false;
  bool _isDownloading = false;

  Future<Directory> _modelsDirectory() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/Zephyr/models');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> modelFile() async {
    final dir = await _modelsDirectory();
    return File('${dir.path}/${spec.fileName}');
  }

  Future<File> partialFile() async {
    final dir = await _modelsDirectory();
    return File('${dir.path}/${spec.fileName}.part');
  }

  Future<File> etagFile() async {
    final dir = await _modelsDirectory();
    return File('${dir.path}/${spec.fileName}.etag');
  }

  Future<File> verifiedMarkerFile() async {
    final dir = await _modelsDirectory();
    return File('${dir.path}/${spec.fileName}.verified');
  }

  /// Checks whether a model file already exists in the app's persistent store
  /// OR was dropped into the app's Documents folder via Finder/Files.
  Future<File?> findExistingModel({bool allowDocumentsSideload = true}) async {
    final target = await modelFile();
    if (await target.exists() && await target.length() > 0) {
      await _deviceMetrics.excludeFromBackup(target.path);
      return target;
    }

    if (allowDocumentsSideload) {
      final docs = await getApplicationDocumentsDirectory();
      final sideload = File('${docs.path}/${spec.fileName}');
      if (await sideload.exists() && await sideload.length() > 0) {
        await _deviceMetrics.excludeFromBackup(sideload.path);
        return sideload;
      }
    }

    return null;
  }

  Future<int> partialBytes() async {
    final part = await partialFile();
    if (!await part.exists()) return 0;
    return part.length();
  }

  Future<bool> isVerified(File file) async {
    final marker = await verifiedMarkerFile();
    if (!await marker.exists()) return false;
    final recorded = (await marker.readAsString()).trim();
    return recorded == spec.sha256;
  }

  Future<void> markVerified() async {
    final marker = await verifiedMarkerFile();
    await marker.writeAsString(spec.sha256, flush: true);
    await _deviceMetrics.excludeFromBackup(marker.path);
  }

  void pause() {
    _pauseRequested = true;
  }

  bool get isDownloading => _isDownloading;

  /// Downloads the model with HTTP Range resume support and verifies SHA-256.
  Stream<ModelDownloadProgress> downloadAndVerify() async* {
    if (_isDownloading) return;
    _isDownloading = true;
    _pauseRequested = false;

    try {
      yield const ModelDownloadProgress(
        phase: ModelDownloadPhase.checking,
        message: 'Checking existing model and free space…',
      );

      final existing = await findExistingModel();
      if (existing != null && await existing.length() == spec.sizeBytes) {
        await _deviceMetrics.excludeFromBackup(existing.path);
        if (await isVerified(existing)) {
          yield ModelDownloadProgress(
            phase: ModelDownloadPhase.ready,
            receivedBytes: spec.sizeBytes,
            totalBytes: spec.sizeBytes,
            message: 'Model already installed and verified.',
          );
          return;
        }
        yield ModelDownloadProgress(
          phase: ModelDownloadPhase.verifying,
          receivedBytes: spec.sizeBytes,
          totalBytes: spec.sizeBytes,
          message: 'Verifying existing model checksum…',
        );
        final ok = await verifySha256(existing);
        if (ok) {
          await markVerified();
          yield ModelDownloadProgress(
            phase: ModelDownloadPhase.ready,
            receivedBytes: spec.sizeBytes,
            totalBytes: spec.sizeBytes,
            message: 'Existing model verified.',
          );
          return;
        }
      }

      final part = await partialFile();
      final etagMeta = await etagFile();
      int existingBytes = await part.exists() ? await part.length() : 0;

      final deviceInfo = await _deviceMetrics.getDeviceInfo();
      final neededBytes = (spec.requiredFreeDiskBytes - existingBytes).clamp(
        0,
        spec.requiredFreeDiskBytes,
      );
      if (deviceInfo != null &&
          deviceInfo.availableDiskBytes > 0 &&
          deviceInfo.availableDiskBytes < neededBytes) {
        yield ModelDownloadProgress(
          phase: ModelDownloadPhase.error,
          receivedBytes: existingBytes,
          totalBytes: spec.sizeBytes,
          message:
              'Not enough free space. Need ${(neededBytes / 1000000000).toStringAsFixed(2)} GB free, '
              'found ${deviceInfo.availableDiskGb.toStringAsFixed(2)} GB.',
        );
        return;
      }

      final request = http.Request('GET', Uri.parse(spec.downloadUrl));
      if (existingBytes > 0 && existingBytes < spec.sizeBytes) {
        request.headers['Range'] = 'bytes=$existingBytes-';
        if (await etagMeta.exists()) {
          final savedEtag = (await etagMeta.readAsString()).trim();
          if (savedEtag.isNotEmpty) {
            request.headers['If-Range'] = savedEtag;
          }
        }
      } else if (existingBytes >= spec.sizeBytes) {
        // Already downloaded completely into .part — jump straight to verify.
        existingBytes = await part.length();
      }

      http.StreamedResponse? response;
      if (existingBytes < spec.sizeBytes) {
        response = await _httpClient.send(request);
        if (response.statusCode != 200 && response.statusCode != 206) {
          yield ModelDownloadProgress(
            phase: ModelDownloadPhase.error,
            receivedBytes: existingBytes,
            totalBytes: spec.sizeBytes,
            message: 'Download failed (HTTP ${response.statusCode}).',
          );
          return;
        }

        final isResume = response.statusCode == 206 && existingBytes > 0;
        if (!isResume) {
          existingBytes = 0;
        }

        final etag = response.headers['etag'];
        if (etag != null && etag.isNotEmpty) {
          await etagMeta.writeAsString(etag, flush: true);
        }

        final sink = part.openWrite(
          mode: isResume ? FileMode.append : FileMode.write,
        );
        var received = existingBytes;
        final total = spec.sizeBytes;
        final stopwatch = Stopwatch()..start();
        var bytesSinceTick = 0;
        var lastEmitMs = 0;

        try {
          await for (final chunk in response.stream) {
            if (_pauseRequested) {
              await sink.flush();
              await sink.close();
              await _deviceMetrics.excludeFromBackup(part.path);
              yield ModelDownloadProgress(
                phase: ModelDownloadPhase.paused,
                receivedBytes: received,
                totalBytes: total,
                message: 'Download paused. Resume anytime.',
              );
              return;
            }
            sink.add(chunk);
            received += chunk.length;
            bytesSinceTick += chunk.length;

            final elapsedMs = stopwatch.elapsedMilliseconds;
            if (elapsedMs - lastEmitMs >= 250 || received >= total) {
              final dt = (elapsedMs - lastEmitMs).clamp(1, 60000) / 1000.0;
              final speed = bytesSinceTick / dt;
              lastEmitMs = elapsedMs;
              bytesSinceTick = 0;
              yield ModelDownloadProgress(
                phase: ModelDownloadPhase.downloading,
                receivedBytes: received,
                totalBytes: total,
                bytesPerSecond: speed,
              );
            }
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
        await _deviceMetrics.excludeFromBackup(part.path);
      }

      yield ModelDownloadProgress(
        phase: ModelDownloadPhase.verifying,
        receivedBytes: await part.length(),
        totalBytes: spec.sizeBytes,
        message: 'Verifying SHA-256 checksum…',
      );

      final verified = await verifySha256(part);
      if (!verified) {
        yield ModelDownloadProgress(
          phase: ModelDownloadPhase.error,
          receivedBytes: await part.length(),
          totalBytes: spec.sizeBytes,
          message:
              'Checksum mismatch. Delete the partial file and try downloading again.',
        );
        return;
      }

      final destination = await modelFile();
      if (await destination.exists()) {
        await destination.delete();
      }
      await part.rename(destination.path);
      if (await etagMeta.exists()) {
        await etagMeta.delete();
      }
      await _deviceMetrics.excludeFromBackup(destination.path);
      await markVerified();

      yield ModelDownloadProgress(
        phase: ModelDownloadPhase.ready,
        receivedBytes: spec.sizeBytes,
        totalBytes: spec.sizeBytes,
        message: 'Model downloaded and verified.',
      );
    } on SocketException catch (e) {
      final partial = await partialBytes();
      yield ModelDownloadProgress(
        phase: ModelDownloadPhase.paused,
        receivedBytes: partial,
        totalBytes: spec.sizeBytes,
        message: 'Network interrupted (${e.message}). Tap Resume to continue.',
      );
    } catch (e) {
      final partial = await partialBytes();
      yield ModelDownloadProgress(
        phase: ModelDownloadPhase.error,
        receivedBytes: partial,
        totalBytes: spec.sizeBytes,
        message: 'Download error: $e',
      );
    } finally {
      _isDownloading = false;
    }
  }

  Future<bool> verifySha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase() == spec.sha256.toLowerCase();
  }

  Future<void> deleteModelAndPartial() async {
    for (final file in [
      await modelFile(),
      await partialFile(),
      await etagFile(),
      await verifiedMarkerFile(),
    ]) {
      if (await file.exists()) {
        await file.delete();
      }
    }
  }
}
