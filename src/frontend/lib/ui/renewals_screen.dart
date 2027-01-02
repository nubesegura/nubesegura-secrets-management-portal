import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/renewal_models.dart';
import '../api/renewals_browser.dart';
import '../app/app_theme.dart';
import '../l10n/app_localizations.dart';
import 'entry_view.dart';
import 'history_screen.dart';
import 'labels.dart';

/// The register: what is overdue first, then what comes next. The open entry
/// is a panel on a wide window and the whole page on a narrow one.
class RenewalsScreen extends StatefulWidget {
  const RenewalsScreen({
    super.key,
    required this.browser,
    required this.accounts,
    required this.canEdit,
    required this.showEntry,
    required this.onOpen,
    required this.onClose,
    required this.onRegister,
    required this.onChange,
    required this.onRenew,
    required this.onEdit,
    required this.onRemove,
  });

  final RenewalsBrowser browser;
  final List<Account> accounts;

  /// `SecOps`: edits, and sees the marks of the secrets.
  final bool canEdit;

  /// The address is the one of an entry.
  final bool showEntry;
  final VoidCallback onOpen;
  final VoidCallback onClose;
  final VoidCallback onRegister;
  final ValueChanged<RenewalEntry> onChange;
  final ValueChanged<RenewalEntry> onRenew;
  final VoidCallback onEdit;
  final ValueChanged<RenewalEntry> onRemove;

  @override
  State<RenewalsScreen> createState() => _RenewalsScreenState();
}

class _RenewalsScreenState extends State<RenewalsScreen> {
  static const double _panelWidth = 360;

  /// From these widths, at the normal text size, the list has columns.
  static const double _columnsWidth = 600;
  static const double _accountColumnWidth = 800;

  final Map<String, FocusNode> _rows = <String, FocusNode>{};

  /// The row of the open entry, brought into view once.
  final GlobalKey _openRow = GlobalKey();

  /// Something was on top of this page.
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    // After the frame: loading notifies who is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.browser.start(widget.accounts, check: widget.canEdit);
        _showOpenRow();
      }
    });
  }

  @override
  void dispose() {
    for (final FocusNode node in _rows.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _showOpenRow() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reveal(_openRow.currentContext);
    });
  }

  /// Scrolls the list only as much as [row] needs to be seen.
  void _reveal(BuildContext? row) {
    if (row == null) return;
    for (final ScrollPositionAlignmentPolicy policy
        in <ScrollPositionAlignmentPolicy>[
          ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ]) {
      Scrollable.ensureVisible(row, alignmentPolicy: policy);
    }
  }

  /// Back from an entry, a panel or a dialog, the focus returns to the row.
  void _returnFocus(BuildContext context) {
    final bool current = ModalRoute.isCurrentOf(context) ?? true;
    if (!current) {
      _covered = true;
    } else if (_covered) {
      _covered = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final FocusNode? row = _rows[widget.browser.focusRow];
        row?.requestFocus();
        // The row of an entry that was removed has no place any more.
        if (row?.context case final BuildContext place when place.mounted) {
          _reveal(place);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    _returnFocus(context);
    return ListenableBuilder(
      listenable: widget.browser,
      builder: (BuildContext context, _) {
        final RenewalEntry? open = widget.showEntry
            ? widget.browser.selected
            : null;
        if (open == null) return _list(context);
        if (!HistoryScreen.hasPanel(context)) return _entry(open);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(child: _list(context)),
            const VerticalDivider(width: 1),
            SizedBox(
              width: _panelWidth,
              child: _entry(open, onClose: widget.onClose),
            ),
          ],
        );
      },
    );
  }

  Widget _entry(RenewalEntry open, {VoidCallback? onClose}) => EntryView(
    entry: open,
    account: entryAccountText(widget.accounts, open),
    mark: widget.browser.markOf(open),
    onlyRemove: widget.browser.onlyRemove(open),
    notice: widget.browser.notice,
    canEdit: widget.canEdit,
    onChange: () => widget.onChange(open),
    onRenew: () => widget.onRenew(open),
    onEdit: widget.onEdit,
    onRemove: () => widget.onRemove(open),
    onClose: onClose,
  );

  Widget _list(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final RenewalsBrowser r = widget.browser;
    final RenewalList? data = r.data;
    if (r.failure case final failure?) {
      // What an edit left to say is not lost with the register.
      return Column(
        children: <Widget>[
          if (r.notice case final RenewalNotice notice)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: NoticeLine(notice),
            ),
          Expanded(
            child: FailureView(failure: failure, onRetry: r.reload),
          ),
        ],
      );
    }
    if (data == null) {
      return Center(
        child: CircularProgressIndicator(semanticsLabel: l10n.loading),
      );
    }
    final List<RenewalEntry> shown = dueEntries(data.entries, r.filter);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // Large text needs the room of more lines, not of columns.
        final double width =
            constraints.maxWidth / MediaQuery.textScalerOf(context).scale(1);
        final bool columns = width >= _columnsWidth;
        final bool accountColumn = width >= _accountColumnWidth;
        // The page behind has its own color, which would hide the ink.
        return Material(
          type: MaterialType.transparency,
          // Every row is built, so that the open one can be brought into view.
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: _header(context, data, shown.length),
                ),
                if (data.entries.isEmpty)
                  _empty(l10n.noRegistered)
                else if (shown.isEmpty)
                  _empty(l10n.nothingDue),
                if (columns && shown.isNotEmpty)
                  ListTile(
                    title: _columns(
                      accountColumn ? Text(l10n.accountLabel) : null,
                      Text(l10n.secretLabel),
                      Text(l10n.columnEvery),
                      Text(l10n.nextDate),
                    ),
                    trailing: const SizedBox(width: AppSpacing.lg),
                  ),
                for (final RenewalEntry e in shown)
                  widget.showEntry && r.selected?.key == e.key
                      ? KeyedSubtree(
                          key: _openRow,
                          child: _row(context, e, columns, accountColumn),
                        )
                      : _row(context, e, columns, accountColumn),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _empty(String message) => Padding(
    padding: const EdgeInsets.all(AppSpacing.lg),
    child: Semantics(
      liveRegion: true,
      child: Text(message, textAlign: TextAlign.center),
    ),
  );

  /// The notices, the filters and the main action.
  Widget _header(BuildContext context, RenewalList data, int shown) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final RenewalsBrowser r = widget.browser;
    int count(DueFilter filter) => dueEntries(data.entries, filter).length;
    const SizedBox gap = SizedBox(height: AppSpacing.sm);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (r.notice case final RenewalNotice notice
            when !widget.showEntry) ...<Widget>[NoticeLine(notice), gap],
        if (!data.complete) ...<Widget>[
          MarkLine.warning(context, l10n.registerNotComplete),
          gap,
        ],
        if (!widget.canEdit) ...<Widget>[
          MarkLine(l10n.auditorNoState, icon: Icons.info_outline),
          gap,
        ],
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            for (final (DueFilter filter, String label)
                in <(DueFilter, String)>[
                  (DueFilter.all, l10n.filterAll(count(DueFilter.all))),
                  (DueFilter.month, l10n.filterMonth(count(DueFilter.month))),
                  (
                    DueFilter.fortnight,
                    l10n.filterFortnight(count(DueFilter.fortnight)),
                  ),
                ])
              ChoiceChip(
                label: Text(label),
                selected: r.filter == filter,
                onSelected: (_) => r.choose(filter),
              ),
            if (widget.canEdit)
              FilledButton.icon(
                icon: const Icon(Icons.add),
                label: Text(l10n.registerSecret),
                onPressed: widget.accounts.isEmpty ? null : widget.onRegister,
              ),
          ],
        ),
        if (widget.canEdit && widget.accounts.isEmpty) ...<Widget>[
          gap,
          Text(l10n.noAccounts),
        ],
        gap,
        Text(l10n.renewalsHelp),
        Semantics(liveRegion: true, child: Text(l10n.entriesShown(shown))),
      ],
    );
  }

  Widget _columns(Widget? account, Widget secret, Widget every, Widget next) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (account != null) ...<Widget>[
          Expanded(flex: 4, child: account),
          const SizedBox(width: AppSpacing.md),
        ],
        Expanded(flex: 5, child: secret),
        const SizedBox(width: AppSpacing.md),
        Expanded(flex: 2, child: every),
        const SizedBox(width: AppSpacing.md),
        Expanded(flex: 2, child: next),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    RenewalEntry e,
    bool columns,
    bool accountColumn,
  ) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ColorScheme colors = Theme.of(context).colorScheme;
    final SecretMark? mark = widget.browser.markOf(e);
    final Widget account = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(entryAccountText(widget.accounts, e)),
        if (e.environment != Environment.development)
          environmentMark(context, e.environment),
      ],
    );
    final Widget secret = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(e.name),
        if (!accountColumn) account,
        DueLine(e.daysLeft),
        if (mark != null) MarkLine.warning(context, markText(l10n, mark)),
      ],
    );
    return DecoratedBox(
      key: ValueKey<String>(e.key),
      // A bar at the side sets the overdue rows apart.
      decoration: BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(
            width: AppSpacing.xs,
            color: e.overdue ? colors.error : Colors.transparent,
          ),
          bottom: BorderSide(color: colors.outlineVariant),
        ),
      ),
      child: ListTile(
        focusNode: _rows.putIfAbsent(e.key, FocusNode.new),
        selected: widget.showEntry && widget.browser.selected?.key == e.key,
        onTap: () {
          widget.browser.open(e);
          widget.onOpen();
        },
        title: columns
            ? _columns(
                accountColumn ? account : null,
                secret,
                Text(l10n.periodDays(e.periodDays)),
                Text(formatDay(e.nextDate)),
              )
            : secret,
        subtitle: columns
            ? null
            : Text(
                '${formatDay(e.nextDate)} - ${l10n.everyDays(e.periodDays)}',
              ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}
