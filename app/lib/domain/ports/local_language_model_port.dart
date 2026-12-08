import 'package:equatable/equatable.dart';

import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';

/// Explicit local language-model availability states (`Stage 07`).
enum LocalModelAvailabilityState {
  notInstalled('NOT_INSTALLED', 'Not installed'),
  ready('READY', 'Ready'),
  loading('LOADING', 'Loading'),
  unsupportedOnPhone('UNSUPPORTED', 'Unsupported on this phone'),
  error('ERROR', 'Error');

  const LocalModelAvailabilityState(this.code, this.label);
  final String code;
  final String label;

  static LocalModelAvailabilityState fromCode(String? raw) {
    for (final v in values) {
      if (v.code == raw) return v;
    }
    return LocalModelAvailabilityState.notInstalled;
  }
}

/// Verified runtime/device metadata for optional on-device LLM support.
class LocalModelStatus extends Equatable {
  const LocalModelStatus({
    required this.state,
    this.runtimeVersion = 'None bundled (deterministic fallback)',
    this.modelIdentifier = 'None installed',
    this.storageBytes = 0,
    this.supportedAbiArm64 = false,
    this.totalRamMb,
    this.guardrailReason,
    this.lastError,
  });

  static const LocalModelStatus notBundledFallback = LocalModelStatus(
    state: LocalModelAvailabilityState.notInstalled,
    runtimeVersion: 'None bundled (deterministic fallback)',
    modelIdentifier: 'None installed',
    storageBytes: 0,
  );

  final LocalModelAvailabilityState state;
  final String runtimeVersion;
  final String modelIdentifier;
  final int storageBytes;
  final bool supportedAbiArm64;
  final int? totalRamMb;
  final String? guardrailReason;
  final String? lastError;

  String get formattedStorage => storageBytes <= 0
      ? '0 MB'
      : '${(storageBytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  LocalModelStatus copyWith({
    LocalModelAvailabilityState? state,
    String? runtimeVersion,
    String? modelIdentifier,
    int? storageBytes,
    bool? supportedAbiArm64,
    int? totalRamMb,
    String? guardrailReason,
    bool clearGuardrailReason = false,
    String? lastError,
    bool clearLastError = false,
  }) {
    return LocalModelStatus(
      state: state ?? this.state,
      runtimeVersion: runtimeVersion ?? this.runtimeVersion,
      modelIdentifier: modelIdentifier ?? this.modelIdentifier,
      storageBytes: storageBytes ?? this.storageBytes,
      supportedAbiArm64: supportedAbiArm64 ?? this.supportedAbiArm64,
      totalRamMb: totalRamMb ?? this.totalRamMb,
      guardrailReason: clearGuardrailReason
          ? null
          : (guardrailReason ?? this.guardrailReason),
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }

  @override
  List<Object?> get props => [
    state,
    runtimeVersion,
    modelIdentifier,
    storageBytes,
    supportedAbiArm64,
    totalRamMb,
    guardrailReason,
    lastError,
  ];
}

/// Battery and thermal guardrails gating optional on-device LLM inference.
/// Never claims zero battery cost; skips heavy local inference under low SOC,
/// OS Battery Saver, or thermal stress unless explicitly overridden by the user.
abstract final class LocalModelGuardrailEvaluator {
  static const int minBatterySocForLlm = 15;

  static String? evaluateSkipReason({
    required TelemetrySnapshot? snapshot,
    required bool allowLowBatteryOverride,
  }) {
    if (allowLowBatteryOverride || snapshot == null) return null;

    final soc = snapshot.socPct.value;
    if (soc != null && soc <= minBatterySocForLlm) {
      return 'Skipped local language model at $soc% battery (<= $minBatterySocForLlm%); using offline deterministic rules.';
    }

    if (snapshot.isOsPowerSaveMode.value == true) {
      return 'Skipped local language model while System Battery Saver is ON; using offline deterministic rules.';
    }

    final thermal = snapshot.thermalSeverity.value;
    if (thermal == ThermalSeverity.moderate ||
        thermal == ThermalSeverity.severe ||
        thermal == ThermalSeverity.critical) {
      return 'Skipped local language model due to ${thermal!.label.toLowerCase()} thermal state; using offline deterministic rules.';
    }

    return null;
  }
}

/// Thin platform boundary for optional local language model execution.
/// Hides Android MethodChannel / native runtime details from domain and UI code.
abstract interface class LocalLanguageModelPort {
  Future<LocalModelStatus> getStatus();

  Future<LocalModelStatus> prepareIfEligible({required bool optedIn});

  Future<String?> generateStructuredPlanJson({
    required String promptJson,
    required Duration timeout,
  });

  Future<void> cancelActive();

  Future<void> releaseMemory();

  Future<LocalModelStatus> deleteInstalledModel();
}
