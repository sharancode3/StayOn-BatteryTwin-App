import 'package:equatable/equatable.dart';

import 'provenance.dart';

/// Ordered activity segment inside a [MissionPlan] (`05-data-model.md` Table 5).
class MissionSegment extends Equatable {
  MissionSegment({
    required this.segmentId,
    required this.missionId,
    required this.seqOrder,
    required this.taskType,
    required this.durationMin,
    required this.priority,
    required this.brightnessTier,
    required this.networkSignalTier,
    required this.cameraTier,
    required this.thermalAssumption,
    this.displayLabel,
    this.isStandbyPadding = false,
  }) {
    if (segmentId.trim().isEmpty) {
      throw ArgumentError.value(segmentId, 'segmentId', 'Cannot be empty');
    }
    if (missionId.trim().isEmpty) {
      throw ArgumentError.value(missionId, 'missionId', 'Cannot be empty');
    }
    if (seqOrder < 0) {
      throw ArgumentError.value(seqOrder, 'seqOrder', 'Must be >= 0');
    }
    if (durationMin < 1 || durationMin > 1440) {
      throw ArgumentError.value(
        durationMin,
        'durationMin',
        'Segment duration must be in 1..1440 minutes',
      );
    }
  }

  final String segmentId;
  final String missionId;
  final int seqOrder;
  final MissionTaskType taskType;
  final int durationMin;
  final SegmentPriority priority;
  final BrightnessTier brightnessTier;
  final NetworkSignalTier networkSignalTier;
  final CameraTier cameraTier;
  final ThermalAssumption thermalAssumption;
  final String? displayLabel;
  final bool isStandbyPadding;

  String get effectiveLabel {
    final trimmed = displayLabel?.trim();
    if (trimmed == null || trimmed.isEmpty) return taskType.label;
    if (trimmed.toLowerCase() == taskType.label.toLowerCase()) {
      return taskType.label;
    }
    return isStandbyPadding ? trimmed : '$trimmed (${taskType.label})';
  }

  MissionSegment copyWith({
    String? segmentId,
    String? missionId,
    int? seqOrder,
    MissionTaskType? taskType,
    int? durationMin,
    SegmentPriority? priority,
    BrightnessTier? brightnessTier,
    NetworkSignalTier? networkSignalTier,
    CameraTier? cameraTier,
    ThermalAssumption? thermalAssumption,
    String? displayLabel,
    bool clearDisplayLabel = false,
    bool? isStandbyPadding,
  }) {
    return MissionSegment(
      segmentId: segmentId ?? this.segmentId,
      missionId: missionId ?? this.missionId,
      seqOrder: seqOrder ?? this.seqOrder,
      taskType: taskType ?? this.taskType,
      durationMin: durationMin ?? this.durationMin,
      priority: priority ?? this.priority,
      brightnessTier: brightnessTier ?? this.brightnessTier,
      networkSignalTier: networkSignalTier ?? this.networkSignalTier,
      cameraTier: cameraTier ?? this.cameraTier,
      thermalAssumption: thermalAssumption ?? this.thermalAssumption,
      displayLabel: clearDisplayLabel
          ? null
          : (displayLabel ?? this.displayLabel),
      isStandbyPadding: isStandbyPadding ?? this.isStandbyPadding,
    );
  }

  @override
  List<Object?> get props => [
    segmentId,
    missionId,
    seqOrder,
    taskType,
    durationMin,
    priority,
    brightnessTier,
    networkSignalTier,
    cameraTier,
    thermalAssumption,
    displayLabel,
    isStandbyPadding,
  ];
}

/// Validated user or preset mission plan (`05-data-model.md` Table 4 & `WF-05`).
class MissionPlan extends Equatable {
  MissionPlan({
    required this.missionId,
    required this.title,
    required this.isPreset,
    this.presetCode,
    required this.horizonMin,
    this.nextChargeEpochMs,
    this.reserveSocPct = 15,
    required this.createdAtEpochMs,
    required this.updatedAtEpochMs,
    this.isDeleted = false,
    required List<MissionSegment> segments,
  }) : segments = List<MissionSegment>.unmodifiable(
         _sortAndValidate(
           missionId: missionId,
           title: title,
           horizonMin: horizonMin,
           nextChargeEpochMs: nextChargeEpochMs,
           reserveSocPct: reserveSocPct,
           createdAtEpochMs: createdAtEpochMs,
           updatedAtEpochMs: updatedAtEpochMs,
           segments: segments,
         ),
       );

  static List<MissionSegment> _sortAndValidate({
    required String missionId,
    required String title,
    required int horizonMin,
    required int? nextChargeEpochMs,
    required int reserveSocPct,
    required int createdAtEpochMs,
    required int updatedAtEpochMs,
    required List<MissionSegment> segments,
  }) {
    if (missionId.trim().isEmpty) {
      throw ArgumentError.value(missionId, 'missionId', 'Cannot be empty');
    }
    if (title.trim().isEmpty) {
      throw ArgumentError.value(
        title,
        'title',
        'Mission title cannot be empty',
      );
    }
    if (horizonMin < 5 || horizonMin > 1440) {
      throw ArgumentError.value(
        horizonMin,
        'horizonMin',
        'horizonMin must be in 5..1440 minutes',
      );
    }
    if (reserveSocPct < 5 || reserveSocPct > 50) {
      throw ArgumentError.value(
        reserveSocPct,
        'reserveSocPct',
        'reserveSocPct must be in 5..50%',
      );
    }
    if (createdAtEpochMs < 0 || updatedAtEpochMs < createdAtEpochMs) {
      throw ArgumentError(
        'Invalid mission timestamps (created=$createdAtEpochMs, updated=$updatedAtEpochMs)',
      );
    }
    if (nextChargeEpochMs != null && nextChargeEpochMs <= createdAtEpochMs) {
      throw ArgumentError.value(
        nextChargeEpochMs,
        'nextChargeEpochMs',
        'nextChargeEpochMs must follow mission creation time',
      );
    }
    if (segments.isEmpty) {
      throw ArgumentError(
        'MissionPlan must contain at least one MissionSegment',
      );
    }

    final sorted = List<MissionSegment>.from(segments)
      ..sort((a, b) => a.seqOrder.compareTo(b.seqOrder));

    int totalDuration = 0;
    for (int i = 0; i < sorted.length; i++) {
      final seg = sorted[i];
      if (seg.missionId != missionId) {
        throw ArgumentError(
          'Segment ${seg.segmentId} belongs to ${seg.missionId}, expected $missionId',
        );
      }
      if (seg.seqOrder != i) {
        throw ArgumentError(
          'MissionSegment seqOrder must be contiguous starting at 0 (expected $i, got ${seg.seqOrder})',
        );
      }
      totalDuration += seg.durationMin;
    }

    if (totalDuration > horizonMin) {
      throw ArgumentError(
        'Total segment duration ($totalDuration min) exceeds mission horizon ($horizonMin min)',
      );
    }

    return sorted;
  }

  final String missionId;
  final String title;
  final bool isPreset;
  final String? presetCode;
  final int horizonMin;
  final int? nextChargeEpochMs;
  final int reserveSocPct;
  final int createdAtEpochMs;
  final int updatedAtEpochMs;
  final bool isDeleted;
  final List<MissionSegment> segments;

  int get totalSegmentDurationMin =>
      segments.fold<int>(0, (sum, s) => sum + s.durationMin);

  int get unallocatedHorizonMin => horizonMin - totalSegmentDurationMin;

  /// Appends a trailing `standby` segment when [totalSegmentDurationMin] is
  /// shorter than [horizonMin] (`WF-05` padding rule).
  MissionPlan withStandbyPadding({String? paddingSegmentId}) {
    final remaining = unallocatedHorizonMin;
    if (remaining <= 0) return this;
    final nextSeq = segments.length;
    final standby = MissionSegment(
      segmentId: paddingSegmentId ?? '${missionId}_pad_$nextSeq',
      missionId: missionId,
      seqOrder: nextSeq,
      taskType: MissionTaskType.standby,
      durationMin: remaining,
      priority: SegmentPriority.deferrable,
      brightnessTier: BrightnessTier.low,
      networkSignalTier: NetworkSignalTier.wifiGood,
      cameraTier: CameraTier.none,
      thermalAssumption: ThermalAssumption.coolNormal,
      displayLabel: 'Standby until next charge',
      isStandbyPadding: true,
    );
    return MissionPlan(
      missionId: missionId,
      title: title,
      isPreset: isPreset,
      presetCode: presetCode,
      horizonMin: horizonMin,
      nextChargeEpochMs: nextChargeEpochMs,
      reserveSocPct: reserveSocPct,
      createdAtEpochMs: createdAtEpochMs,
      updatedAtEpochMs: updatedAtEpochMs,
      isDeleted: isDeleted,
      segments: [...segments, standby],
    );
  }

  @override
  List<Object?> get props => [
    missionId,
    title,
    isPreset,
    presetCode,
    horizonMin,
    nextChargeEpochMs,
    reserveSocPct,
    createdAtEpochMs,
    updatedAtEpochMs,
    isDeleted,
    segments,
  ];
}
