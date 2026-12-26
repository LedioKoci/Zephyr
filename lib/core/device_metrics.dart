import 'dart:async';
import 'package:flutter/services.dart';

enum ThermalState {
  nominal,
  fair,
  serious,
  critical,
  unknown;

  static ThermalState fromString(String? value) {
    switch (value) {
      case 'nominal':
        return ThermalState.nominal;
      case 'fair':
        return ThermalState.fair;
      case 'serious':
        return ThermalState.serious;
      case 'critical':
        return ThermalState.critical;
      default:
        return ThermalState.unknown;
    }
  }

  String get label {
    switch (this) {
      case ThermalState.nominal:
        return 'Nominal (Cool)';
      case ThermalState.fair:
        return 'Fair (Warm)';
      case ThermalState.serious:
        return 'Serious (Hot)';
      case ThermalState.critical:
        return 'Critical';
      case ThermalState.unknown:
        return 'Unknown';
    }
  }
}

class DeviceInfo {
  const DeviceInfo({
    required this.physicalMemoryBytes,
    required this.osVersion,
    required this.deviceModel,
    required this.availableDiskBytes,
    required this.memoryFootprintBytes,
    required this.availableMemoryBytes,
    required this.thermalState,
  });

  final int physicalMemoryBytes;
  final String osVersion;
  final String deviceModel;
  final int availableDiskBytes;
  final int memoryFootprintBytes;
  final int availableMemoryBytes;
  final ThermalState thermalState;

  double get physicalMemoryGb => physicalMemoryBytes / (1024 * 1024 * 1024);
  double get availableDiskGb => availableDiskBytes / 1000000000;
  double get memoryFootprintMb => memoryFootprintBytes / (1024 * 1024);
  double get availableMemoryMb => availableMemoryBytes / (1024 * 1024);

  /// Conservative check matching the project brief (8 GB recommended, 6 GB floor).
  bool get isRecommendedDevice => physicalMemoryBytes >= 7500000000;
  bool get isMinimumSupported => physicalMemoryBytes >= 5500000000;
}

class MemorySnapshot {
  const MemorySnapshot({
    required this.memoryFootprintBytes,
    required this.availableMemoryBytes,
    required this.thermalState,
    required this.timestamp,
  });

  final int memoryFootprintBytes;
  final int availableMemoryBytes;
  final ThermalState thermalState;
  final DateTime timestamp;

  double get memoryFootprintMb => memoryFootprintBytes / (1024 * 1024);
  double get availableMemoryMb => availableMemoryBytes / (1024 * 1024);
}

sealed class SystemEvent {
  const SystemEvent();
}

class MemoryWarningEvent extends SystemEvent {
  const MemoryWarningEvent();
}

class ThermalStateChangedEvent extends SystemEvent {
  const ThermalStateChangedEvent(this.state);
  final ThermalState state;
}

class DeviceMetricsService {
  DeviceMetricsService({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel =
           methodChannel ?? const MethodChannel('com.zephyr.app/device_info'),
       _eventChannel =
           eventChannel ?? const EventChannel('com.zephyr.app/system_events');

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  Stream<SystemEvent>? _cachedEvents;

  Future<DeviceInfo?> getDeviceInfo() async {
    try {
      final result = await _methodChannel.invokeMapMethod<String, dynamic>(
        'getDeviceInfo',
      );
      if (result == null) return null;
      return DeviceInfo(
        physicalMemoryBytes: (result['physicalMemoryBytes'] as int?) ?? 0,
        osVersion: (result['osVersion'] as String?) ?? 'unknown',
        deviceModel: (result['deviceModel'] as String?) ?? 'unknown',
        availableDiskBytes: (result['availableDiskBytes'] as int?) ?? 0,
        memoryFootprintBytes: (result['memoryFootprintBytes'] as int?) ?? 0,
        availableMemoryBytes: (result['availableMemoryBytes'] as int?) ?? 0,
        thermalState: ThermalState.fromString(
          result['thermalState'] as String?,
        ),
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<MemorySnapshot?> getMemoryAndThermal() async {
    try {
      final result = await _methodChannel.invokeMapMethod<String, dynamic>(
        'getMemoryAndThermal',
      );
      if (result == null) return null;
      return MemorySnapshot(
        memoryFootprintBytes: (result['memoryFootprintBytes'] as int?) ?? 0,
        availableMemoryBytes: (result['availableMemoryBytes'] as int?) ?? 0,
        thermalState: ThermalState.fromString(
          result['thermalState'] as String?,
        ),
        timestamp: DateTime.now(),
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> excludeFromBackup(String path) async {
    try {
      await _methodChannel.invokeMethod<bool>('excludeFromBackup', {
        'path': path,
      });
    } on MissingPluginException {
      // Non-iOS test environments ignore this cleanly.
    }
  }

  Stream<SystemEvent> get systemEvents {
    return _cachedEvents ??= _eventChannel
        .receiveBroadcastStream()
        .map<SystemEvent?>((event) {
          if (event is! String) return null;
          if (event == 'memoryWarning') {
            return const MemoryWarningEvent();
          }
          if (event.startsWith('thermalState:')) {
            final value = event.substring('thermalState:'.length);
            return ThermalStateChangedEvent(ThermalState.fromString(value));
          }
          return null;
        })
        .where((e) => e != null)
        .cast<SystemEvent>();
  }
}
