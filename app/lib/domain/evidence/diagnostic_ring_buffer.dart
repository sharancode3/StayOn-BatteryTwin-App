import 'dart:collection';

import 'package:equatable/equatable.dart';

enum DiagnosticCategory {
  capabilityProbe('CAPABILITY_PROBE'),
  calibrationAccepted('CALIBRATION_ACCEPTED'),
  calibrationSkipped('CALIBRATION_SKIPPED'),
  retentionPrune('RETENTION_PRUNE'),
  exportAction('EXPORT_ACTION'),
  clearAll('CLEAR_ALL');

  const DiagnosticCategory(this.code);
  final String code;
}

class DiagnosticEntry extends Equatable {
  const DiagnosticEntry({
    required this.timestampMs,
    required this.category,
    required this.code,
    required this.summary,
  });

  final int timestampMs;
  final DiagnosticCategory category;
  final String code;
  final String summary;

  @override
  List<Object?> get props => [timestampMs, category, code, summary];
}

/// Bounded local non-PII diagnostic ring buffer (`03-TRD.md` §10, max 500
/// entries). Stores only status codes and coarse telemetry/calibration reasons —
/// never hardware serials, IMEIs, SSIDs, coordinates, or app inventories.
class DiagnosticRingBuffer {
  DiagnosticRingBuffer({this.maxEntries = 500});

  final int maxEntries;
  final ListQueue<DiagnosticEntry> _entries = ListQueue<DiagnosticEntry>();

  void record({
    required int timestampMs,
    required DiagnosticCategory category,
    required String code,
    required String summary,
  }) {
    // Avoid flooding identical short-window skip codes back-to-back.
    if (category == DiagnosticCategory.calibrationSkipped &&
        _entries.isNotEmpty &&
        _entries.last.category == DiagnosticCategory.calibrationSkipped &&
        _entries.last.code == code &&
        (timestampMs - _entries.last.timestampMs).abs() < 60 * 1000) {
      return;
    }
    if (_entries.length >= maxEntries) {
      _entries.removeFirst();
    }
    _entries.addLast(
      DiagnosticEntry(
        timestampMs: timestampMs,
        category: category,
        code: code,
        summary: summary,
      ),
    );
  }

  List<DiagnosticEntry> recentDescending({int limit = 25}) {
    final all = _entries.toList().reversed;
    return List<DiagnosticEntry>.unmodifiable(all.take(limit));
  }

  int get length => _entries.length;

  void clear() {
    _entries.clear();
  }
}
