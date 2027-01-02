import 'package:material_ui/material_ui.dart';

import '../api/renewal_models.dart';
import '../api/renewals_browser.dart';
import '../app/app_theme.dart';
import '../l10n/app_localizations.dart';
import 'labels.dart';

/// What an edit left to say.
class NoticeLine extends StatelessWidget {
  const NoticeLine(this.notice, {super.key});

  final RenewalNotice notice;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Semantics(
      liveRegion: true,
      child: MarkLine.warning(context, switch (notice) {
        RenewalNotice.changedMeanwhile => l10n.changedMeanwhile,
        RenewalNotice.notConfirmed => l10n.editNotConfirmed,
      }),
    );
  }
}

/// One entry and, for `SecOps`, its actions.
class EntryView extends StatelessWidget {
  const EntryView({
    super.key,
    required this.entry,
    required this.account,
    required this.mark,
    required this.onlyRemove,
    required this.notice,
    required this.canEdit,
    required this.onChange,
    required this.onRenew,
    required this.onEdit,
    required this.onRemove,
    this.onClose,
  });

  final RenewalEntry entry;
  final String account;
  final SecretMark? mark;

  /// The secret is not as when it was registered.
  final bool onlyRemove;
  final RenewalNotice? notice;
  final bool canEdit;
  final VoidCallback onChange;
  final VoidCallback onRenew;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  /// Given in the side panel; the full page has the back button.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    Widget gap(Widget child) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: child,
    );
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: <Widget>[
        if (onClose != null)
          Row(
            children: <Widget>[
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    l10n.entryTitle,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
              IconButton(
                tooltip: l10n.close,
                icon: const Icon(Icons.close),
                onPressed: onClose,
              ),
            ],
          ),
        if (notice case final RenewalNotice said) gap(NoticeLine(said)),
        gap(Text(entry.name, style: theme.textTheme.titleMedium)),
        gap(Text(account)),
        gap(environmentMark(context, entry.environment)),
        gap(DueLine(entry.daysLeft)),
        if (mark case final SecretMark found)
          gap(MarkLine.warning(context, markText(l10n, found))),
        gap(Text('${l10n.nextDate}: ${formatDay(entry.nextDate)}')),
        gap(Text(l10n.everyDays(entry.periodDays))),
        gap(Text('${l10n.startDay}: ${formatDay(entry.startDay)}')),
        gap(Text(l10n.editedBy(entry.editedBy))),
        gap(Text(formatTime(entry.editedAt))),
        if (canEdit) ...<Widget>[
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: <Widget>[
              if (onlyRemove)
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.error,
                    foregroundColor: theme.colorScheme.onError,
                  ),
                  onPressed: onRemove,
                  child: Text(l10n.remove),
                )
              else ...<Widget>[
                FilledButton(
                  onPressed: onChange,
                  child: Text(l10n.changeSecret),
                ),
                OutlinedButton(
                  onPressed: onRenew,
                  child: Text(l10n.alreadyRenewed),
                ),
                TextButton(onPressed: onEdit, child: Text(l10n.edit)),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                  ),
                  onPressed: onRemove,
                  child: Text(l10n.remove),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}
