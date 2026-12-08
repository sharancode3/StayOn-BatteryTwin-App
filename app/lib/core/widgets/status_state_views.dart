import 'package:flutter/material.dart';

import '../../domain/models/provenance.dart';
import '../theme/stay_on_tokens.dart';
import 'candy_button.dart';
import 'provenance_badge.dart';
import 'sticker_card.dart';

/// Standardized empty, loading, stale, charging, error, and unavailable status
/// card with plain-English copy and triple-encoded badges.
class StatusStateCard extends StatelessWidget {
  const StatusStateCard({
    super.key,
    required this.title,
    required this.message,
    this.freshness,
    this.provenance,
    this.isLoading = false,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String message;
  final FreshnessState? freshness;
  final ProvenanceKind? provenance;
  final bool isLoading;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final Color background = switch (freshness) {
      FreshnessState.aging || FreshnessState.stale => p.amberTint,
      FreshnessState.fresh => p.emeraldTint,
      null => p.cardSurface,
    };

    return StickerCard(
      backgroundColor: background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (provenance == ProvenanceKind.unavailable && freshness == null)
                ProvenanceBadge.freshness(null, compact: true)
              else if (freshness != null)
                ProvenanceBadge.freshness(freshness!, compact: true),
              if (provenance != null)
                ProvenanceBadge.provenance(provenance!, compact: true),
            ],
          ),
          if (freshness != null || provenance != null)
            const SizedBox(height: StayOnTokens.space3),
          Row(
            children: [
              if (isLoading) ...[
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: p.violetAccent,
                  ),
                ),
                const SizedBox(width: StayOnTokens.space2),
              ],
              Expanded(child: Text(title, style: textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: StayOnTokens.space2),
          Text(
            message,
            style: textTheme.bodyMedium?.copyWith(color: p.inkPrimary),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: StayOnTokens.space3),
            CandySecondaryButton(label: actionLabel!, onPressed: onAction),
          ],
        ],
      ),
    );
  }
}

enum ActionFeedbackTone { saved, undone, permissionDenied, stale, info }

/// Brief, accessible status confirmation banner for saved, undone,
/// permission-denied, and stale states. Uses `Semantics(liveRegion: true)`
/// and honors reduced motion (`Duration.zero`).
class ActionFeedbackBanner extends StatelessWidget {
  const ActionFeedbackBanner({
    super.key,
    required this.message,
    this.tone = ActionFeedbackTone.info,
  });

  factory ActionFeedbackBanner.fromMessage(String message, {Key? key}) {
    final lower = message.toLowerCase();
    final ActionFeedbackTone tone;
    if (lower.contains('undid') ||
        lower.contains('reverted') ||
        lower.contains('restored')) {
      tone = ActionFeedbackTone.undone;
    } else if (lower.contains('denied') ||
        lower.contains('blocked') ||
        lower.contains('muted') ||
        lower.contains('could not post') ||
        lower.contains('not granted')) {
      tone = ActionFeedbackTone.permissionDenied;
    } else if (lower.contains('stale') || lower.contains('needs a refresh')) {
      tone = ActionFeedbackTone.stale;
    } else if (lower.contains('saved') ||
        lower.contains('applied') ||
        lower.contains('allowed') ||
        lower.contains('sent')) {
      tone = ActionFeedbackTone.saved;
    } else {
      tone = ActionFeedbackTone.info;
    }
    return ActionFeedbackBanner(key: key, message: message, tone: tone);
  }

  final String message;
  final ActionFeedbackTone tone;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final (Color bg, Color iconColor, IconData icon) = switch (tone) {
      ActionFeedbackTone.saved => (
        p.emeraldTint,
        p.emeraldInk,
        Icons.check_circle_outline,
      ),
      ActionFeedbackTone.undone => (p.violetTint, p.violetAccent, Icons.undo),
      ActionFeedbackTone.permissionDenied => (
        p.berryTint,
        p.berryInk,
        Icons.notifications_off_outlined,
      ),
      ActionFeedbackTone.stale => (
        p.amberTint,
        p.inkPrimary,
        Icons.history_toggle_off,
      ),
      ActionFeedbackTone.info => (
        p.violetTint,
        p.violetAccent,
        Icons.info_outline,
      ),
    };

    final banner = Semantics(
      liveRegion: true,
      container: true,
      child: StickerCard(
        isFlat: true,
        backgroundColor: bg,
        padding: const EdgeInsets.symmetric(
          horizontal: StayOnTokens.space3,
          vertical: StayOnTokens.space2,
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: iconColor),
            const SizedBox(width: StayOnTokens.space2),
            Expanded(
              child: Text(
                message,
                style: textTheme.bodyMedium?.copyWith(
                  color: p.inkPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final duration = StayOnTokens.motionDuration(
      context,
      StayOnTokens.durationQuick,
    );
    if (duration == Duration.zero) {
      return banner;
    }

    return TweenAnimationBuilder<double>(
      key: ValueKey<String>('${tone.name}:$message'),
      tween: Tween(begin: 0.0, end: 1.0),
      duration: duration,
      curve: StayOnTokens.curveEmphasized,
      builder: (context, t, child) {
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * 4.0),
            child: child,
          ),
        );
      },
      child: banner,
    );
  }
}
