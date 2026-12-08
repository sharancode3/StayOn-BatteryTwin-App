import 'package:equatable/equatable.dart';

import 'provenance.dart';

/// Singleton device hardware capability summary (`05-data-model.md` Table 1).
/// Stores only coarse manufacturer/model/SDK class without hardware serials,
/// IMEI, ANDROID_ID, or advertising IDs.
class DeviceCapabilityProfile extends Equatable {
  DeviceCapabilityProfile({
    this.capabilityId = 1,
    required this.coarseDeviceKey,
    required this.supportsChargeCounter,
    required this.supportsCurrentNow,
    required this.supportsCurrentAverage,
    required this.supportsEnergyCounter,
    required this.supportsThermalStatus,
    required this.supportsCycleCount,
    this.supportsBatterySaverSettingsIntent = false,
    required this.currentSignConvention,
    required this.probedAtEpochMs,
  }) {
    if (capabilityId <= 0) {
      throw ArgumentError.value(
        capabilityId,
        'capabilityId',
        'capabilityId must be positive (singleton 1)',
      );
    }
    if (coarseDeviceKey.trim().isEmpty) {
      throw ArgumentError.value(
        coarseDeviceKey,
        'coarseDeviceKey',
        'coarseDeviceKey cannot be empty',
      );
    }
    if (probedAtEpochMs < 0) {
      throw ArgumentError.value(
        probedAtEpochMs,
        'probedAtEpochMs',
        'probedAtEpochMs must be non-negative',
      );
    }
  }

  factory DeviceCapabilityProfile.unprobed({
    String coarseDeviceKey = 'UNPROBED_DEVICE',
    int probedAtEpochMs = 0,
  }) {
    return DeviceCapabilityProfile(
      coarseDeviceKey: coarseDeviceKey,
      supportsChargeCounter: false,
      supportsCurrentNow: false,
      supportsCurrentAverage: false,
      supportsEnergyCounter: false,
      supportsThermalStatus: false,
      supportsCycleCount: false,
      supportsBatterySaverSettingsIntent: false,
      currentSignConvention: CurrentSignConvention.unknown,
      probedAtEpochMs: probedAtEpochMs,
    );
  }

  final int capabilityId;
  final String coarseDeviceKey;
  final bool supportsChargeCounter;
  final bool supportsCurrentNow;
  final bool supportsCurrentAverage;
  final bool supportsEnergyCounter;
  final bool supportsThermalStatus;
  final bool supportsCycleCount;
  final bool supportsBatterySaverSettingsIntent;
  final CurrentSignConvention currentSignConvention;
  final int probedAtEpochMs;

  @override
  List<Object?> get props => [
    capabilityId,
    coarseDeviceKey,
    supportsChargeCounter,
    supportsCurrentNow,
    supportsCurrentAverage,
    supportsEnergyCounter,
    supportsThermalStatus,
    supportsCycleCount,
    supportsBatterySaverSettingsIntent,
    currentSignConvention,
    probedAtEpochMs,
  ];
}
