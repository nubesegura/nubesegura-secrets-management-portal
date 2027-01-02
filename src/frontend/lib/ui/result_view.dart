import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../app/app_theme.dart';
import '../l10n/app_localizations.dart';
import 'labels.dart';

/// What is known about the attempt, and where to go next.
class ResultView extends StatelessWidget {
  const ResultView({
    super.key,
    required this.outcome,
    required this.secret,
    required this.backLabel,
    required this.onBack,
    required this.onHistory,
  });

  final ChangeOutcome outcome;
  final String secret;
  final String backLabel;
  final VoidCallback onBack;
  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final StatusColors status = theme.extension<StatusColors>()!;
    final (
      IconData icon,
      Color color,
      String message,
    ) = switch (outcome.status) {
      ChangeStatus.changed => (
        Icons.check_circle_outline,
        status.success,
        l10n.secretChanged,
      ),
      ChangeStatus.notChanged => (
        Icons.cancel_outlined,
        theme.colorScheme.error,
        l10n.secretNotChanged,
      ),
      ChangeStatus.unknown => (
        Icons.help_outline,
        status.warning,
        l10n.resultUnknown,
      ),
    };
    final DateTime? time = outcome.time;
    final String? cause = causeText(l10n, outcome.cause);
    final DateTime? next = outcome.renewal?.nextDate;
    // Notes under the result: a date that did not move is not a failure of
    // the change.
    final String? date = switch (outcome.renewal?.status) {
      RenewalStatus.notUpdated => l10n.renewalNotUpdated,
      RenewalStatus.notChecked => l10n.renewalNotChecked,
      _ => null,
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppSpacing.maxMessageWidth,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 48, color: color),
              const SizedBox(height: AppSpacing.md),
              Semantics(
                header: true,
                liveRegion: true,
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              for (final String line in <String>[
                ?cause,
                if (time != null) formatTime(time),
                secret,
                if (outcome.status == ChangeStatus.changed) l10n.useNewValue,
                if (next != null)
                  outcome.renewal!.status == RenewalStatus.kept
                      ? l10n.nextRenewalKept(formatDay(next))
                      : l10n.nextRenewal(formatDay(next)),
                if (outcome.status == ChangeStatus.unknown) l10n.unknownRenew,
              ]) ...<Widget>[
                const SizedBox(height: AppSpacing.sm),
                Text(line, textAlign: TextAlign.center),
              ],
              if (date != null) ...<Widget>[
                const SizedBox(height: AppSpacing.md),
                Semantics(
                  liveRegion: true,
                  child: MarkLine.warning(context, date),
                ),
              ],
              if (outcome.noticeFailed) ...<Widget>[
                const SizedBox(height: AppSpacing.md),
                MarkLine.warning(context, l10n.noticeNotSent),
              ],
              const SizedBox(height: AppSpacing.lg),
              FilledButton(
                autofocus: true,
                onPressed: onBack,
                child: Text(backLabel),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextButton(onPressed: onHistory, child: Text(l10n.viewInHistory)),
            ],
          ),
        ),
      ),
    );
  }
}
