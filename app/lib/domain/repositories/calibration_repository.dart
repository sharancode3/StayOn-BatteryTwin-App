import '../models/calibration_profile.dart';

/// Persistence port for the device-specific `alpha_dev` calibration state.
abstract interface class CalibrationRepository {
  Future<CalibrationProfile?> getProfile();
  Future<void> saveProfile(CalibrationProfile profile);
  Future<void> resetProfile({
    required String coarseDeviceKey,
    required int nowEpochMs,
  });
}
