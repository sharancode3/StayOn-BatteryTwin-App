import '../../domain/models/device_capability_profile.dart';
import '../../domain/repositories/device_capability_repository.dart';
import '../db/stay_on_sql_executor.dart';
import '../mappers/device_capability_mapper.dart';

class SqliteDeviceCapabilityRepository implements DeviceCapabilityRepository {
  const SqliteDeviceCapabilityRepository(this._db);

  final StayOnSqlDatabase _db;

  @override
  Future<DeviceCapabilityProfile?> getProfile() async {
    final rows = await _db.rawQuery(
      'SELECT * FROM device_capabilities WHERE capability_id = 1 LIMIT 1;',
    );
    if (rows.isEmpty) return null;
    return DeviceCapabilityMapper.fromRow(rows.first);
  }

  @override
  Future<void> saveProfile(DeviceCapabilityProfile profile) async {
    final row = DeviceCapabilityMapper.toRow(profile);
    await _db.rawInsert(
      '''
INSERT OR REPLACE INTO device_capabilities (
  capability_id,
  coarse_device_key,
  supports_charge_counter,
  supports_current_now,
  supports_current_avg,
  supports_energy_counter,
  supports_thermal_status,
  supports_cycle_count,
  current_sign_convention,
  probed_at_epoch_ms
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
''',
      [
        row['capability_id'],
        row['coarse_device_key'],
        row['supports_charge_counter'],
        row['supports_current_now'],
        row['supports_current_avg'],
        row['supports_energy_counter'],
        row['supports_thermal_status'],
        row['supports_cycle_count'],
        row['current_sign_convention'],
        row['probed_at_epoch_ms'],
      ],
    );
  }
}
