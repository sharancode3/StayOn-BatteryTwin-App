import '../models/device_capability_profile.dart';

/// Persistence port for the handset's probed hardware capabilities.
abstract interface class DeviceCapabilityRepository {
  Future<DeviceCapabilityProfile?> getProfile();
  Future<void> saveProfile(DeviceCapabilityProfile profile);
}
