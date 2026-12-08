import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import '../models/forecast_run.dart';
import '../models/mission_plan.dart';
import '../models/provenance.dart';
import 'evidence_evaluator.dart';

/// Locally derived routine/charge-window suggestion built strictly from
/// repeated adherence-confirmed plans saved on this phone — never from
/// background location, silent Calendar reads, or UsageStats polling.
class LearnedRoutinePattern extends Equatable {
  const LearnedRoutinePattern({
    required this.patternId,
    required this.label,
    required this.timeBucket,
    required this.dominantTaskType,
    required this.typicalHorizonMin,
    required this.typicalReservePct,
    required this.supportingRunCount,
    required this.confidenceLabel,
    this.isUserEdited = false,
    this.isDeleted = false,
    required this.updatedAtEpochMs,
  });

  final String patternId;
  final String label;
  final String timeBucket;
  final MissionTaskType dominantTaskType;
  final int typicalHorizonMin;
  final int typicalReservePct;
  final int supportingRunCount;
  final String confidenceLabel;
  final bool isUserEdited;
  final bool isDeleted;
  final int updatedAtEpochMs;

  LearnedRoutinePattern copyWith({
    String? label,
    MissionTaskType? dominantTaskType,
    int? typicalHorizonMin,
    int? typicalReservePct,
    int? supportingRunCount,
    String? confidenceLabel,
    bool? isUserEdited,
    bool? isDeleted,
    int? updatedAtEpochMs,
  }) {
    return LearnedRoutinePattern(
      patternId: patternId,
      label: label ?? this.label,
      timeBucket: timeBucket,
      dominantTaskType: dominantTaskType ?? this.dominantTaskType,
      typicalHorizonMin: typicalHorizonMin ?? this.typicalHorizonMin,
      typicalReservePct: typicalReservePct ?? this.typicalReservePct,
      supportingRunCount: supportingRunCount ?? this.supportingRunCount,
      confidenceLabel: confidenceLabel ?? this.confidenceLabel,
      isUserEdited: isUserEdited ?? this.isUserEdited,
      isDeleted: isDeleted ?? this.isDeleted,
      updatedAtEpochMs: updatedAtEpochMs ?? this.updatedAtEpochMs,
    );
  }

  @override
  List<Object?> get props => [
    patternId,
    label,
    timeBucket,
    dominantTaskType,
    typicalHorizonMin,
    typicalReservePct,
    supportingRunCount,
    confidenceLabel,
    isUserEdited,
    isDeleted,
    updatedAtEpochMs,
  ];
}

abstract final class RoutinePatternLearner {
  static const int minRepeatedRuns = 2;

  static String timeBucketForEpoch(int epochMs) {
    final hour = DateTime.fromMillisecondsSinceEpoch(epochMs).hour;
    if (hour >= 5 && hour < 12) return 'Morning';
    if (hour >= 12 && hour < 17) return 'Afternoon';
    if (hour >= 17 && hour < 22) return 'Evening';
    return 'Night';
  }

  /// Derives simple routine/charge-window suggestions solely from non-overlapping,
  /// adherence-confirmed (`MATCHED_PLAN`), `COMPLETED_CLEAN` runs on this phone,
  /// respecting any persisted user edits or deletions.
  static List<LearnedRoutinePattern> detectPatterns({
    required List<ForecastRun> measuredRuns,
    required Map<String, MissionPlan> missionsById,
    List<LearnedRoutinePattern> persistedOverrides = const [],
  }) {
    final Map<String, LearnedRoutinePattern> byId = {
      for (final p in persistedOverrides) p.patternId: p,
    };

    // Only accept clean, confirmed non-simulated runs with matching plans.
    final eligible =
        measuredRuns.where((r) {
            if (r.isSimulated ||
                r.validationStatus != ValidationStatus.completedClean ||
                r.activityAdherence != ActivityAdherence.matchedPlan ||
                EvidenceEvaluator.isLegacySyntheticPassiveRun(
                  run: r,
                  mission: missionsById[r.missionId],
                )) {
              return false;
            }
            return missionsById.containsKey(r.missionId);
          }).toList()
          ..sort((a, b) => a.createdAtEpochMs.compareTo(b.createdAtEpochMs));

    final Map<String, List<({ForecastRun run, MissionPlan plan})>> groups = {};
    for (final run in eligible) {
      final plan = missionsById[run.missionId]!;
      final nonStandby = plan.segments
          .where((s) => s.taskType != MissionTaskType.standby)
          .toList();
      final dominant = nonStandby.isNotEmpty
          ? (List<MissionSegment>.from(nonStandby)
                  ..sort((a, b) => b.durationMin.compareTo(a.durationMin)))
                .first
                .taskType
          : plan.segments.first.taskType;
      final bucket = timeBucketForEpoch(run.createdAtEpochMs);
      final key = 'routine_${bucket.toLowerCase()}_${dominant.dbValue}';
      groups.putIfAbsent(key, () => []).add((run: run, plan: plan));
    }

    final List<LearnedRoutinePattern> results = [];
    for (final entry in groups.entries) {
      final id = entry.key;
      final existing = byId[id];
      if (existing != null && existing.isDeleted) {
        continue;
      }
      final items = entry.value;
      if (items.length < minRepeatedRuns && existing == null) {
        continue;
      }

      if (existing != null && existing.isUserEdited) {
        results.add(
          existing.copyWith(supportingRunCount: math.max(items.length, 1)),
        );
        continue;
      }

      final horizons = [for (final x in items) x.plan.horizonMin]..sort();
      final reserves = [for (final x in items) x.plan.reserveSocPct]..sort();
      final int medianH = horizons[horizons.length ~/ 2];
      final int medianR = reserves[reserves.length ~/ 2];
      final int hSpread = horizons.last - horizons.first;
      final bucket = timeBucketForEpoch(items.first.run.createdAtEpochMs);
      final nonStandby = items.first.plan.segments
          .where((s) => s.taskType != MissionTaskType.standby)
          .toList();
      final dom = nonStandby.isNotEmpty
          ? nonStandby.first.taskType
          : items.first.plan.segments.first.taskType;

      final String conf = items.length >= 3 && hSpread <= 45
          ? 'Medium (${items.length} confirmed runs)'
          : 'Low (${items.length} confirmed runs)';

      results.add(
        LearnedRoutinePattern(
          patternId: id,
          label: '$bucket ${dom.label}',
          timeBucket: bucket,
          dominantTaskType: dom,
          typicalHorizonMin: medianH,
          typicalReservePct: medianR,
          supportingRunCount: items.length,
          confidenceLabel: conf,
          isUserEdited: false,
          isDeleted: false,
          updatedAtEpochMs: items.last.run.createdAtEpochMs,
        ),
      );
    }

    // Preserve any standalone user-edited routine patterns not currently duplicated.
    for (final p in persistedOverrides) {
      if (!p.isDeleted &&
          p.isUserEdited &&
          results.every((r) => r.patternId != p.patternId)) {
        results.add(p);
      }
    }

    results.sort(
      (a, b) => b.supportingRunCount.compareTo(a.supportingRunCount),
    );
    return results;
  }
}
