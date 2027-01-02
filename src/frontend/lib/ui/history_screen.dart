import 'package:material_ui/material_ui.dart';

import '../api/history_browser.dart';
import '../api/models.dart';
import '../app/app_theme.dart';
import '../l10n/app_localizations.dart';
import 'history_filters.dart';
import 'labels.dart';
import 'message_view.dart';
import 'record_view.dart';

/// Every attempt, newest first. The open record is a panel on a wide window
/// and the whole page on a narrow one.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({
    super.key,
    required this.browser,
    required this.accounts,
    required this.onOpen,
    required this.onClose,
  });

  final HistoryBrowser browser;
  final List<Account> accounts;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  /// Whether the window has room for the record beside the list.
  static bool hasPanel(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 1000;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  static const double _panelWidth = 360;

  /// From this width the filters are in sight and the list has columns.
  static const double _columnsWidth = 600;

  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: widget.browser.offset,
  );

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => widget.browser.offset = _scroll.offset);
    // After the frame: loading notifies who is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.browser.start();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.browser,
      builder: (BuildContext context, _) {
        final HistoryRecord? open = widget.browser.selected;
        if (open == null) return _list(context);
        if (!HistoryScreen.hasPanel(context)) {
          return RecordView(record: open, accounts: widget.accounts);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(child: _list(context)),
            const VerticalDivider(width: 1),
            SizedBox(
              width: _panelWidth,
              child: RecordView(
                record: open,
                accounts: widget.accounts,
                onClose: widget.onClose,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _list(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final HistoryBrowser h = widget.browser;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth >= _columnsWidth;
        final Widget filters = Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: wide
              ? HistoryFilterFields(browser: h, accounts: widget.accounts)
              : OutlinedButton.icon(
                  icon: const Icon(Icons.filter_list),
                  label: Text(
                    h.filters.active == 0
                        ? l10n.filters
                        : l10n.filtersActive(h.filters.active),
                  ),
                  onPressed: () => _showFilters(context),
                ),
        );
        // The page behind has its own color, which would hide the ink.
        return Material(
          type: MaterialType.transparency,
          child: ListView(
            controller: _scroll,
            children: <Widget>[
              filters,
              if (wide && h.records.isNotEmpty)
                ListTile(
                  title: _columns(
                    Text(l10n.columnWhen),
                    Text(l10n.reviewSecret),
                    Text(l10n.resultFilter),
                  ),
                ),
              for (final HistoryRecord r in h.records) _row(context, r, wide),
              ..._end(context),
            ],
          ),
        );
      },
    );
  }

  /// What follows the records: never a list that ends without saying how.
  List<Widget> _end(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final HistoryBrowser h = widget.browser;
    final DateTime? until = h.searchedUntil;
    const EdgeInsets padding = EdgeInsets.all(AppSpacing.md);
    if (h.failure != null) {
      return <Widget>[
        FailureView(
          failure: h.failure!,
          onRetry: h.older,
          // The access may be fine again, and an Auditor has no other screen.
          retryRefused: true,
        ),
      ];
    }
    if (h.loading || until == null) {
      return <Widget>[
        Padding(
          padding: padding,
          child: Center(
            child: CircularProgressIndicator(semanticsLabel: l10n.loading),
          ),
        ),
      ];
    }
    if (!h.hasOlder) {
      if (h.records.isNotEmpty) return const <Widget>[];
      final bool filtered = h.filters.active > 0;
      return <Widget>[
        MessageView(
          icon: Icons.history,
          message: filtered ? l10n.historyNoMatches : l10n.historyEmpty,
          secondary: filtered
              ? MessageAction(l10n.clear, h.clearFilters)
              : null,
        ),
      ];
    }
    return <Widget>[
      Padding(
        padding: padding,
        child: Column(
          children: <Widget>[
            Text(
              l10n.searchedBack(formatDay(until)),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(onPressed: h.older, child: Text(l10n.loadOlder)),
          ],
        ),
      ),
    ];
  }

  Widget _columns(Widget when, Widget secret, Widget result) {
    return Row(
      children: <Widget>[
        Expanded(flex: 3, child: when),
        const SizedBox(width: AppSpacing.md),
        Expanded(flex: 4, child: secret),
        const SizedBox(width: AppSpacing.md),
        Expanded(flex: 2, child: result),
      ],
    );
  }

  Widget _row(BuildContext context, HistoryRecord r, bool wide) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Environment? environment = r.practice
        ? Environment.practice
        : r.environment;
    final bool edit = r.kind == RecordKind.renewal;
    final String? dates = edit ? editDates(l10n, r) : null;
    final Widget mark = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (edit) EditMark(r.action) else ResultMark(r.result),
        if (dates != null) Text(dates),
      ],
    );
    // Only what needs a warning is marked in the list.
    final Widget? warning =
        environment == null || environment == Environment.development
        ? null
        : environmentMark(context, environment);
    final String when = formatTime(r.time);
    final String secret = r.secret ?? l10n.notRead;
    final String? account = accountTextOf(widget.accounts, r.account);
    final Widget? where = account == null ? null : Text(account);
    return ListTile(
      key: ValueKey<String>(r.changeId),
      selected: widget.browser.selected?.changeId == r.changeId,
      onTap: () {
        widget.browser.open(r);
        widget.onOpen();
      },
      title: wide
          ? _columns(
              Text(when),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[Text(secret), ?where, ?warning],
              ),
              mark,
            )
          : Text(secret),
      subtitle: wide
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                mark,
                ?where,
                ?warning,
                Text('${r.userName} - $when'),
              ],
            ),
    );
  }

  Future<void> _showFilters(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ListenableBuilder(
          listenable: widget.browser,
          builder: (BuildContext context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              HistoryFilterFields(
                browser: widget.browser,
                accounts: widget.accounts,
                stacked: true,
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.done),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
