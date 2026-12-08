import 'package:flutter/services.dart';

import '../domain/ports/local_language_model_port.dart';

/// Platform channel adapter bridging `dev.batterytwin/local_model` into
/// [LocalLanguageModelPort] with zero native JNI details leaking upward.
class AndroidLocalModelAdapter implements LocalLanguageModelPort {
  AndroidLocalModelAdapter({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('dev.batterytwin/local_model');

  final MethodChannel _channel;

  @override
  Future<LocalModelStatus> getStatus() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>('getStatus');
      return _parseStatus(raw);
    } on MissingPluginException {
      return LocalModelStatus.notBundledFallback;
    } catch (e) {
      return LocalModelStatus(
        state: LocalModelAvailabilityState.error,
        lastError: 'Unable to probe local model status: $e',
      );
    }
  }

  @override
  Future<LocalModelStatus> prepareIfEligible({required bool optedIn}) async {
    if (!optedIn) {
      return getStatus();
    }
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'prepareIfEligible',
        {'optedIn': optedIn},
      );
      return _parseStatus(raw);
    } on MissingPluginException {
      return LocalModelStatus.notBundledFallback;
    } catch (e) {
      return LocalModelStatus(
        state: LocalModelAvailabilityState.error,
        lastError: 'Local model unavailable: $e',
      );
    }
  }

  @override
  Future<String?> generateStructuredPlanJson({
    required String promptJson,
    required Duration timeout,
  }) async {
    try {
      return await _channel
          .invokeMethod<String>('generateStructuredPlanJson', {
            'promptJson': promptJson,
            'timeoutMs': timeout.inMilliseconds,
          })
          .timeout(timeout);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> cancelActive() async {
    try {
      await _channel.invokeMethod<void>('cancelActive');
    } catch (_) {}
  }

  @override
  Future<void> releaseMemory() async {
    try {
      await _channel.invokeMethod<void>('releaseMemory');
    } catch (_) {}
  }

  @override
  Future<LocalModelStatus> deleteInstalledModel() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'deleteInstalledModel',
      );
      return _parseStatus(raw);
    } on MissingPluginException {
      return LocalModelStatus.notBundledFallback;
    } catch (e) {
      return LocalModelStatus(
        state: LocalModelAvailabilityState.error,
        lastError: 'Could not delete local model files: $e',
      );
    }
  }

  static LocalModelStatus _parseStatus(Map<Object?, Object?>? raw) {
    if (raw == null) return LocalModelStatus.notBundledFallback;
    return LocalModelStatus(
      state: LocalModelAvailabilityState.fromCode(raw['state'] as String?),
      runtimeVersion:
          (raw['runtimeVersion'] as String?) ??
          'None bundled (deterministic fallback)',
      modelIdentifier: (raw['modelIdentifier'] as String?) ?? 'None installed',
      storageBytes: (raw['storageBytes'] as int?) ?? 0,
      supportedAbiArm64: (raw['supportedAbiArm64'] as bool?) ?? false,
      totalRamMb: raw['totalRamMb'] as int?,
      guardrailReason: raw['guardrailReason'] as String?,
      lastError: raw['lastError'] as String?,
    );
  }
}
