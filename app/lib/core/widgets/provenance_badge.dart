import 'package:flutter/material.dart';

import '../../domain/models/provenance.dart';
import '../theme/stay_on_tokens.dart';

enum _BadgeTone { emerald, amber, violet, berry, neutral }

/// Triple-encoded pill badge combining tint fill, high-contrast ink/border,
/// distinctive icon, and text label so status never relies on color alone.
class ProvenanceBadge extends StatelessWidget {
  const ProvenanceBadge._(
    this._tone, {
    required this.label,
    required this.icon,
    required this.semanticPrefix,
    this.compact = false,
  });

  factory ProvenanceBadge.provenance(
    ProvenanceKind kind, {
    bool compact = false,
  }) {
    return switch (kind) {
      ProvenanceKind.measuredOsApi => ProvenanceBadge._(
        _BadgeTone.emerald,
        label: kind.label,
        icon: Icons.sensors,
        semanticPrefix: 'Source',
        compact: compact,
      ),
      ProvenanceKind.observedProxy => ProvenanceBadge._(
        _BadgeTone.amber,
        label: kind.label,
        icon: Icons.insights_outlined,
        semanticPrefix: 'Source',
        compact: compact,
      ),
      ProvenanceKind.userEntered => ProvenanceBadge._(
        _BadgeTone.amber,
        label: kind.label,
        icon: Icons.edit_outlined,
        semanticPrefix: 'Source',
        compact: compact,
      ),
      ProvenanceKind.modelEstimate => ProvenanceBadge._(
        _BadgeTone.violet,
        label: kind.label,
        icon: Icons.auto_graph,
        semanticPrefix: 'Source',
        compact: compact,
      ),
      ProvenanceKind.simulated => ProvenanceBadge._(
        _BadgeTone.berry,
        label: kind.label,
        icon: Icons.science_outlined,
        semanticPrefix: 'Source',
        compact: compact,
      ),
      ProvenanceKind.unavailable => ProvenanceBadge._(
        _BadgeTone.neutral,
        label: kind.label,
        icon: Icons.help_outline,
        semanticPrefix: 'Source',
        compact: compact,
      ),
    };
  }

  factory ProvenanceBadge.freshness(
    FreshnessState? state, {
    bool isCharging = false,
    bool compact = false,
  }) {
    if (isCharging) {
      return ProvenanceBadge._(
        _BadgeTone.violet,
        label: 'Charging',
        icon: Icons.battery_charging_full,
        semanticPrefix: 'Power state',
        compact: compact,
      );
    }
    return switch (state) {
      FreshnessState.fresh => ProvenanceBadge._(
        _BadgeTone.emerald,
        label: state!.label,
        icon: Icons.bolt,
        semanticPrefix: 'Freshness',
        compact: compact,
      ),
      FreshnessState.aging => ProvenanceBadge._(
        _BadgeTone.amber,
        label: state!.label,
        icon: Icons.schedule,
        semanticPrefix: 'Freshness',
        compact: compact,
      ),
      FreshnessState.stale => ProvenanceBadge._(
        _BadgeTone.amber,
        label: state!.label,
        icon: Icons.history_toggle_off,
        semanticPrefix: 'Freshness',
        compact: compact,
      ),
      null => ProvenanceBadge._(
        _BadgeTone.neutral,
        label: 'Unavailable',
        icon: Icons.portable_wifi_off,
        semanticPrefix: 'Freshness',
        compact: compact,
      ),
    };
  }

  factory ProvenanceBadge.risk(RiskBand? band, {bool compact = false}) {
    return switch (band) {
      RiskBand.comfortable => ProvenanceBadge._(
        _BadgeTone.emerald,
        label: band!.label,
        icon: Icons.check_circle_outline,
        semanticPrefix: 'Mission risk',
        compact: compact,
      ),
      RiskBand.tightMargin => ProvenanceBadge._(
        _BadgeTone.amber,
        label: band!.label,
        icon: Icons.warning_amber_rounded,
        semanticPrefix: 'Mission risk',
        compact: compact,
      ),
      RiskBand.atRisk || RiskBand.unlikely => ProvenanceBadge._(
        _BadgeTone.berry,
        label: band!.label,
        icon: Icons.error_outline,
        semanticPrefix: 'Mission risk',
        compact: compact,
      ),
      null => ProvenanceBadge._(
        _BadgeTone.neutral,
        label: 'Unavailable',
        icon: Icons.remove_circle_outline,
        semanticPrefix: 'Mission risk',
        compact: compact,
      ),
    };
  }

  factory ProvenanceBadge.control(ActionTier tier, {bool compact = false}) {
    return switch (tier) {
      ActionTier.directSelfControl => ProvenanceBadge.controlType(
        ControlType.directSelfControl,
        compact: compact,
      ),
      ActionTier.settingsHandoff => ProvenanceBadge.controlType(
        ControlType.settingsHandoff,
        compact: compact,
      ),
      ActionTier.simulatedUserPlan => ProvenanceBadge.controlType(
        ControlType.simulated,
        compact: compact,
      ),
    };
  }

  factory ProvenanceBadge.controlType(
    ControlType type, {
    bool compact = false,
    bool showCode = false,
  }) {
    final text = showCode ? '${type.label} (${type.code})' : type.label;
    return switch (type) {
      ControlType.directSelfControl => ProvenanceBadge._(
        _BadgeTone.emerald,
        label: text,
        icon: Icons.tune,
        semanticPrefix: 'Control type ${type.code}',
        compact: compact,
      ),
      ControlType.settingsHandoff => ProvenanceBadge._(
        _BadgeTone.amber,
        label: text,
        icon: Icons.open_in_new,
        semanticPrefix: 'Control type ${type.code}',
        compact: compact,
      ),
      ControlType.userPlanChange => ProvenanceBadge._(
        _BadgeTone.violet,
        label: text,
        icon: Icons.edit_calendar_outlined,
        semanticPrefix: 'Control type ${type.code}',
        compact: compact,
      ),
      ControlType.simulated => ProvenanceBadge._(
        _BadgeTone.berry,
        label: text,
        icon: Icons.science_outlined,
        semanticPrefix: 'Control type ${type.code}',
        compact: compact,
      ),
    };
  }

  final String label;
  final IconData icon;
  final _BadgeTone _tone;
  final String semanticPrefix;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final Color backgroundColor = switch (_tone) {
      _BadgeTone.emerald => p.emeraldTint,
      _BadgeTone.amber => p.amberTint,
      _BadgeTone.violet => p.violetTint,
      _BadgeTone.berry => p.berryTint,
      _BadgeTone.neutral => p.surfaceMuted,
    };
    final Color foregroundColor = switch (_tone) {
      _BadgeTone.berry => p.berryInk,
      _ => p.inkPrimary,
    };
    final textStyle = Theme.of(context).textTheme.labelMedium?.copyWith(
      color: foregroundColor,
      fontSize: compact ? 11 : 12,
    );

    return Semantics(
      label: '$semanticPrefix: $label',
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? StayOnTokens.space2 : StayOnTokens.space3,
          vertical: compact ? 3 : 5,
        ),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(StayOnTokens.radiusPill),
          border: Border.all(
            color: _tone == _BadgeTone.berry ? p.berryInk : p.borderStrong,
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: compact ? 14 : 16, color: foregroundColor),
            const SizedBox(width: 6),
            Flexible(child: Text(label, style: textStyle)),
          ],
        ),
      ),
    );
  }
}
