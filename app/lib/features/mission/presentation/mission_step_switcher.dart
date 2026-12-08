import 'package:flutter/material.dart';

import '../../../core/theme/stay_on_tokens.dart';
import '../../../core/widgets/settings_gear_button.dart';
import '../../assistant/presentation/ask_stay_on_button.dart';
import '../../shell/presentation/shell_state_providers.dart';

/// Compact two-step progress header inside the `Plan` destination linking
/// Step 1 (Plan builder) and Step 2 (Forecast result) without resembling a
/// second bottom navigation bar.
class MissionStepSwitcher extends StatelessWidget {
  const MissionStepSwitcher({super.key, required this.activeStep});

  final MissionWorkspaceStep activeStep;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final bool isResultStep = activeStep == MissionWorkspaceStep.forecast;
    final String stepLabel = isResultStep
        ? 'Step 2 of 2 · Result'
        : 'Step 1 of 2 · Plan';

    return Semantics(
      header: true,
      label: stepLabel,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final actions = Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 2,
            children: [
              AskStayOnButton(
                sourceRoute: isResultStep ? '/plan/forecast' : '/plan',
                screenContextLabel: isResultStep
                    ? 'Plan forecast result'
                    : 'Plan draft',
              ),
              const SettingsGearButton(),
            ],
          );

          return Container(
            padding: const EdgeInsets.symmetric(
              horizontal: StayOnTokens.space3,
              vertical: StayOnTokens.space2,
            ),
            decoration: BoxDecoration(
              color: p.cardSurface,
              borderRadius: BorderRadius.circular(StayOnTokens.radiusCard),
              border: Border.all(
                color: p.borderStrong,
                width: StayOnTokens.borderWidth,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: StayOnTokens.space2,
                    runSpacing: StayOnTokens.space1,
                    children: [
                      Text(
                        stepLabel,
                        style: textTheme.labelLarge?.copyWith(
                          color: p.violetAccent,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      actions,
                    ],
                  ),
                ),
                const SizedBox(height: StayOnTokens.space2),
                Row(
                  children: [
                    Expanded(
                      child: _ProgressBarSegment(
                        active: true,
                        emphasized: !isResultStep,
                      ),
                    ),
                    const SizedBox(width: StayOnTokens.space2),
                    Expanded(
                      child: _ProgressBarSegment(
                        active: isResultStep,
                        emphasized: isResultStep,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ProgressBarSegment extends StatelessWidget {
  const _ProgressBarSegment({required this.active, required this.emphasized});

  final bool active;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      height: 6,
      decoration: BoxDecoration(
        color: emphasized
            ? p.primaryActionBg
            : (active ? p.violetTint : p.borderMuted),
        borderRadius: BorderRadius.circular(StayOnTokens.radiusPill),
      ),
    );
  }
}
