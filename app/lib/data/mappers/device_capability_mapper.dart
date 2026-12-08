import '../../domain/models/device_capability_profile.dart';
import '../../domain/models/provenance.dart';

abstract final class DeviceCapabilityMapper {
  static Map<String, Object?> toRow(DeviceCapabilityProfile model) {
    return {
      'capability_id': model.capabilityId,
      'coarse_device_key': model.coarseDeviceKey,
      'supports_charge_counter': model.supportsChargeCounter ? 1 : 0,
      'supports_current_now': model.supportsCurrentNow ? 1 : 0,
      'supports_current_avg': model.supportsCurrentAverage ? 1 : 0,
      'supports_energy_counter': model.supportsEnergyCounter ? 1 : 0,
      'supports_thermal_status': model.supportsThermalStatus ? 1 : 0,
      'supports_cycle_count': model.supportsCycleCount ? 1 : 0,
      'current_sign_convention': model.currentSignConvention.dbValue,
      'probed_at_epoch_ms': model.probedAtEpochMs,
    };
  }

  static DeviceCapabilityProfile fromRow(Map<String, Object?> row) {
    return DeviceCapabilityProfile(
      capabilityId: row['capability_id'] as int,
      coarseDeviceKey: row['coarse_device_key'] as String,
      supportsChargeCounter: (row['supports_charge_counter'] as int) == 1,
      supportsCurrentNow: (row['supports_current_now'] as int) == 1,
      supportsCurrentAverage: (row['supports_current_avg'] as int) == 1,
      supportsEnergyCounter: (row['supports_energy_counter'] as int) == 1,
      supportsThermalStatus: (row['supports_thermal_status'] as int) == 1,
      supportsCycleCount: (row['supports_cycle_count'] as int) == 1,
      currentSignConvention: CurrentSignConvention.fromDb(
        row['current_sign_convention'] as String,
      ),
      probedAtEpochMs: row['probed_at_epoch_ms'] as int,
    );
  }
}
