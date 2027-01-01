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

/// Frame of every screen with a session: title, account menu and, for
/// `SecOps`, the menu. It draws what stands in the way of a screen.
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

  static const List<String> _paths = <String>[secretsPath, historyPath];
  static const List<IconData> _icons = <IconData>[
    Icons.key_outlined,
    Icons.history,
  ];
  static const List<IconData> _selectedIcons = <IconData>[
    Icons.key,
    Icons.history,
  ];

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
    final List<String> labels = <String>[l10n.navSecrets, l10n.navHistory];
    final SessionInfo? data = state is Loaded<SessionInfo> ? state.data : null;
    final bool allowed = data != null && data.access.entersPortal;
    // The screens of a change cover the menu.
    final bool changing = allowed && path == changePath;
    // Only with two destinations: an Auditor has one and sees no menu.
    // On a narrow window the record is a page of its own.
    final bool reading =
        allowed && path == recordPath && !HistoryScreen.hasPanel(context);
    final bool menu =
        (data?.access.changesSecrets ?? false) && !changing && !reading;
    final int selected = path.startsWith(historyPath) ? 1 : 0;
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
            onDestinationSelected: (int i) => onDestination(_paths[i]),
            destinations: <NavigationRailDestination>[
              for (final (int i, String label) in labels.indexed)
                NavigationRailDestination(
                  icon: Icon(_icons[i]),
                  selectedIcon: Icon(_selectedIcons[i]),
                  label: Text(label),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: body),
        ],
      );
    }

    final String title = reading
        ? l10n.recordTitle
        : changing
        ? open.done
              ? l10n.resultTitle
              : open.item?.name ?? l10n.appTitle
        : !allowed || (rail && selected == 0)
        ? l10n.appTitle
        : labels[selected];
    // The title of the browser tab. It never names a secret.
    return Title(
      title: allowed ? '${labels[selected]} - ${l10n.appTitle}' : l10n.appTitle,
      color: Theme.of(context).colorScheme.primary,
      child: Scaffold(
        appBar: AppBar(
          leading: changing
              ? BackButton(onPressed: () => onDestination(secretsPath))
              : reading
              ? BackButton(onPressed: () => onDestination(historyPath))
              : null,
          title: Semantics(header: true, child: Text(title)),
          actions: <Widget>[
            _AccountMenu(session: session, onSignOut: onSignOut),
          ],
        ),
        body: SafeArea(child: body),
        bottomNavigationBar: menu && !rail
            ? NavigationBar(
                selectedIndex: selected,
                onDestinationSelected: (int i) => onDestination(_paths[i]),
                destinations: <NavigationDestination>[
                  for (final (int i, String label) in labels.indexed)
                    NavigationDestination(
                      icon: Icon(_icons[i]),
                      selectedIcon: Icon(_selectedIcons[i]),
                      label: label,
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
