import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/load_controller.dart';
import '../api/models.dart';
import '../api/open_secret.dart';
import '../l10n/app_localizations.dart';
import '../session/session.dart';
import '../ui/history_screen.dart';
import '../ui/labels.dart';
import '../ui/message_view.dart';
import 'app_theme.dart';
import 'paths.dart';

typedef _Destination = ({
  String path,
  String label,
  IconData icon,
  IconData selected,
});

/// Frame of every screen with a session: title, account menu and the menu. It
/// draws what stands in the way of a screen.
class PortalShell extends StatelessWidget {
  const PortalShell({
    super.key,
    required this.session,
    required this.info,
    required this.open,
    required this.path,
    required this.onDestination,
    required this.onSignOut,
    required this.child,
  });

  final Session session;
  final LoadController<SessionInfo> info;
  final OpenSecret open;
  final String path;
  final ValueChanged<String> onDestination;
  final VoidCallback onSignOut;
  final Widget child;

  /// From this width the menu is on the left, and shows its labels.
  static const double _railWidth = 600;
  static const double _extendedWidth = 840;

  String _changeTitle(AppLocalizations l10n) =>
      open.done ? l10n.resultTitle : open.item?.name ?? l10n.appTitle;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[info, open]),
      builder: (BuildContext context, _) => _build(context, info.state),
    );
  }

  Widget _build(BuildContext context, LoadState<SessionInfo> state) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final double width = MediaQuery.sizeOf(context).width;
    final SessionInfo? data = state is Loaded<SessionInfo> ? state.data : null;
    final bool allowed = data != null && data.access.entersPortal;
    // An Auditor has no secrets to change.
    final List<_Destination> destinations = <_Destination>[
      if (data?.access.changesSecrets ?? false)
        (
          path: secretsPath,
          label: l10n.navSecrets,
          icon: Icons.key_outlined,
          selected: Icons.key,
        ),
      (
        path: renewalsPath,
        label: l10n.navRenewals,
        icon: Icons.event_outlined,
        selected: Icons.event,
      ),
      (
        path: historyPath,
        label: l10n.navHistory,
        icon: Icons.history,
        selected: Icons.history,
      ),
    ];
    final int found = destinations.indexWhere(
      (_Destination d) => path.startsWith(d.path),
    );
    final int selected = found < 0 ? 0 : found;
    // The forms cover the menu. On a narrow window an open record or entry is
    // a page of its own.
    final bool narrow = !HistoryScreen.hasPanel(context);
    final (String? parent, String? heading) = !allowed
        ? (null, null)
        : switch (path) {
            changePath => (secretsPath, _changeTitle(l10n)),
            renewalChangePath => (renewalEntryPath, _changeTitle(l10n)),
            renewalRegisterPath => (renewalsPath, l10n.registerTitle),
            renewalEditPath => (renewalEntryPath, l10n.editTitle),
            renewalEntryPath when narrow => (renewalsPath, l10n.entryTitle),
            recordPath when narrow => (historyPath, l10n.recordTitle),
            _ => (null, null),
          };
    final bool menu = allowed && parent == null;
    final bool rail = menu && width >= _railWidth;

    Widget body = switch (state) {
      Loading<SessionInfo>() => Center(
        child: CircularProgressIndicator(semanticsLabel: l10n.loading),
      ),
      Loaded<SessionInfo>() when allowed => child,
      Failed<SessionInfo>(:final ApiFailure failure)
          when failure.kind != ApiFailureKind.forbidden =>
        FailureView(failure: failure, onRetry: info.load),
      _ => MessageView(
        icon: Icons.lock_outline,
        message: l10n.noGroupMessage,
        secondary: MessageAction(l10n.signOut, session.signOut),
      ),
    };
    if (data != null && data.practice && allowed) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.xs,
            ),
            child: MarkLine.warning(context, l10n.practiceStrip),
          ),
          Expanded(child: body),
        ],
      );
    }
    if (rail) {
      final bool extended = width >= _extendedWidth;
      body = Row(
        children: <Widget>[
          NavigationRail(
            extended: extended,
            labelType: extended
                ? NavigationRailLabelType.none
                : NavigationRailLabelType.all,
            selectedIndex: selected,
            onDestinationSelected: (int i) =>
                onDestination(destinations[i].path),
            destinations: <NavigationRailDestination>[
              for (final _Destination d in destinations)
                NavigationRailDestination(
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selected),
                  label: Text(d.label),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: body),
        ],
      );
    }

    final String section = destinations[selected].label;
    final String title =
        heading ??
        (!allowed || (rail && path == secretsPath) ? l10n.appTitle : section);
    // The title of the browser tab. It never names a secret.
    return Title(
      title: allowed ? '$section - ${l10n.appTitle}' : l10n.appTitle,
      color: Theme.of(context).colorScheme.primary,
      child: Scaffold(
        appBar: AppBar(
          leading: parent == null
              ? null
              : BackButton(onPressed: () => onDestination(parent)),
          title: Semantics(
            header: true,
            // A heading of the portal shrinks before it is cut; the name of a
            // secret can be too long for that.
            child: path == changePath || path == renewalChangePath
                ? Text(title)
                : FittedBox(fit: BoxFit.scaleDown, child: Text(title)),
          ),
          actions: <Widget>[
            _AccountMenu(session: session, onSignOut: onSignOut),
          ],
        ),
        body: SafeArea(child: body),
        bottomNavigationBar: menu && !rail
            ? NavigationBar(
                selectedIndex: selected,
                onDestinationSelected: (int i) =>
                    onDestination(destinations[i].path),
                destinations: <NavigationDestination>[
                  for (final _Destination d in destinations)
                    NavigationDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selected),
                      label: d.label,
                    ),
                ],
              )
            : null,
      ),
    );
  }
}

class _AccountMenu extends StatelessWidget {
  const _AccountMenu({required this.session, required this.onSignOut});

  final Session session;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return PopupMenuButton<void>(
      tooltip: l10n.account,
      icon: const Icon(Icons.account_circle_outlined),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<void>>[
        _UserHeader(session.userName),
        PopupMenuItem<void>(onTap: onSignOut, child: Text(l10n.signOut)),
      ],
    );
  }
}

/// The user name on top of the account menu: a heading, not an option.
class _UserHeader extends PopupMenuEntry<void> {
  const _UserHeader(this.name);

  final String name;

  @override
  double get height => kMinInteractiveDimension;

  @override
  bool represents(void value) => false;

  @override
  State<_UserHeader> createState() => _UserHeaderState();
}

class _UserHeaderState extends State<_UserHeader> {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Semantics(
        header: true,
        child: Text(
          widget.name,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}
