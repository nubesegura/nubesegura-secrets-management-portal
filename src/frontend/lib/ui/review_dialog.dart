import 'package:material_ui/material_ui.dart';

import '../app/app_theme.dart';
import '../l10n/app_localizations.dart';

/// The summary that is confirmed before sending. It closes with what [onSend]
/// gives, or with null on "Back".
class ReviewDialog<T> extends StatefulWidget {
  const ReviewDialog({
    super.key,
    required this.account,
    required this.secret,
    required this.way,
    required this.reason,
    required this.onSend,
  });

  /// The mark of the environment with the name of the account.
  final Widget account;
  final String secret;
  final String way;
  final String reason;
  final Future<T> Function() onSend;

  @override
  State<ReviewDialog<T>> createState() => _ReviewDialogState<T>();
}

class _ReviewDialogState<T> extends State<ReviewDialog<T>> {
  bool _sending = false;

  Future<void> _send() async {
    // A second press before the next frame sends nothing.
    if (_sending) return;
    setState(() => _sending = true);
    final T result = await widget.onSend();
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return PopScope<T>(
      canPop: !_sending,
      child: AlertDialog(
        scrollable: true,
        title: Text(l10n.reviewTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            widget.account,
            const SizedBox(height: AppSpacing.md),
            Text('${l10n.reviewSecret}: ${widget.secret}'),
            const SizedBox(height: AppSpacing.sm),
            Text('${l10n.reviewWay}: ${widget.way}'),
            const SizedBox(height: AppSpacing.sm),
            Text('${l10n.reason}: ${widget.reason}'),
            const SizedBox(height: AppSpacing.md),
            Text(l10n.noSecondApproval),
            if (_sending) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              LinearProgressIndicator(semanticsLabel: l10n.sending),
            ],
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: _sending ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.back),
          ),
          FilledButton(
            onPressed: _sending ? null : _send,
            child: Text(l10n.changeSecret),
          ),
        ],
      ),
    );
  }
}
