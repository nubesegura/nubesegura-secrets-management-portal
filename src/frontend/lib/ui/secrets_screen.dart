import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api/age.dart';
import '../api/load_controller.dart';
import '../api/models.dart';
import '../api/secrets_browser.dart';
import '../app/app_theme.dart';
import '../l10n/app_localizations.dart';
import 'labels.dart';
import 'message_view.dart';

/// Accounts and their enabled secrets.
class SecretsScreen extends StatelessWidget {
  const SecretsScreen({
    super.key,
    required this.browser,
    required this.accounts,
    required this.onOpen,
    required this.clock,
  });

  final SecretsBrowser browser;
  final List<Account> accounts;
  final ValueChanged<SecretItem> onOpen;
  final Clock clock;

  /// From this width the list has columns.
  static const double _columnsWidth = 600;
  static const double _minHeight = 480;

  @override
  Widget build(BuildContext context) {
    if (accounts.isEmpty) {
      return MessageView(
        icon: Icons.inbox_outlined,
        message: AppLocalizations.of(context).noAccounts,
      );
    }
    return ListenableBuilder(
      listenable: browser,
      builder: (BuildContext context, _) {
        final AppLocalizations l10n = AppLocalizations.of(context);
        final Account? account = browser.account;
        final LoadController<SecretList>? list = browser.list;
        final Widget content = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  DropdownButtonFormField<String>(
                    key: const ValueKey<String>('account'),
                    initialValue: account?.slug,
                    isExpanded: true,
                    // A long account takes the lines it needs.
                    isDense: false,
                    itemHeight: null,
                    selectedItemBuilder: (BuildContext context) => <Widget>[
                      for (final Account a in accounts)
                        chosenText(accountText(a)),
                    ],
                    decoration: InputDecoration(
                      labelText: l10n.accountLabel,
                      border: const OutlineInputBorder(),
                    ),
                    items: <DropdownMenuItem<String>>[
                      for (final Account a in accounts)
                        DropdownMenuItem<String>(
                          value: a.slug,
                          child: Text(accountText(a)),
                        ),
                    ],
                    onChanged: (String? slug) => browser.choose(
                      accounts.firstWhere((Account a) => a.slug == slug),
                    ),
                  ),
                  if (account != null) ...<Widget>[
                    const SizedBox(height: AppSpacing.sm),
                    environmentMark(context, account.environment),
                  ],
                ],
              ),
            ),
            Expanded(
              child: list == null
                  ? MessageView(
                      icon: Icons.key_outlined,
                      message: l10n.chooseAccount,
                    )
                  : ListenableBuilder(
                      listenable: list,
                      builder: (BuildContext context, _) =>
                          switch (list.state) {
                            Loading<SecretList>() => Center(
                              child: CircularProgressIndicator(
                                semanticsLabel: l10n.loading,
                              ),
                            ),
                            Failed<SecretList>(:final failure) => FailureView(
                              failure: failure,
                              onRetry: browser.reload,
                            ),
                            Loaded<SecretList>(:final SecretList data) => _list(
                              context,
                              data,
                            ),
                          },
                    ),
            ),
          ],
        );
        // A low window scrolls the whole screen, so the list keeps its room.
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) =>
              SingleChildScrollView(
                child: SizedBox(
                  height: math.max(constraints.maxHeight, _minHeight),
                  child: content,
                ),
              ),
        );
      },
    );
  }

  Widget _list(BuildContext context, SecretList data) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (data.secrets.isEmpty && data.complete) {
      return MessageView(icon: Icons.inbox_outlined, message: l10n.noSecrets);
    }
    final String wanted = browser.search.toLowerCase();
    final List<SecretItem> found = <SecretItem>[
      for (final SecretItem s in data.secrets)
        if (s.name.toLowerCase().contains(wanted)) s,
    ];
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool columns = constraints.maxWidth >= _columnsWidth;
        // The page behind has its own color, which would hide the ink.
        return Material(
          type: MaterialType.transparency,
          child: ListView(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: TextFormField(
                  initialValue: browser.search,
                  decoration: InputDecoration(
                    labelText: l10n.searchByName,
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: browser.find,
                ),
              ),
              if (!data.complete)
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: MarkLine.warning(context, l10n.partialList),
                ),
              if (columns)
                ListTile(
                  title: _columns(
                    context,
                    Text(l10n.columnName),
                    Text(l10n.columnDescription),
                    Text(l10n.columnLastChange),
                  ),
                  trailing: const SizedBox(width: AppSpacing.lg),
                ),
              if (found.isEmpty && wanted.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text(l10n.noMatches, textAlign: TextAlign.center),
                ),
              for (final SecretItem s in found) _row(context, s, columns),
            ],
          ),
        );
      },
    );
  }

  Widget _columns(BuildContext context, Widget a, Widget b, Widget c) {
    return Row(
      children: <Widget>[
        Expanded(flex: 3, child: a),
        const SizedBox(width: AppSpacing.md),
        Expanded(flex: 3, child: b),
        const SizedBox(width: AppSpacing.md),
        Expanded(flex: 2, child: c),
      ],
    );
  }

  Widget _row(BuildContext context, SecretItem s, bool columns) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final WhyNot? why = s.whyNot;
    final String? note = why == null ? s.description : whyNotText(l10n, why);
    final DateTime? changed = s.lastChanged;
    final String day = changed == null
        ? ''
        : dateWithAge(l10n, formatDay(changed), changed, clock());
    return ListTile(
      key: ValueKey<String>(s.secret),
      enabled: why == null,
      onTap: why == null ? () => onOpen(s) : null,
      title: columns
          ? _columns(context, Text(s.name), Text(note ?? ''), Text(day))
          : Text(s.name),
      subtitle: columns
          ? null
          : Text(
              <String>[
                ?note,
                if (day.isNotEmpty) l10n.lastChangeUtc(day),
              ].join('\n'),
            ),
      trailing: why == null
          ? const Icon(Icons.chevron_right)
          : const SizedBox(width: AppSpacing.lg),
    );
  }
}
