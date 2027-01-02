import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/age.dart';
import '../api/api_client.dart';
import '../api/history_browser.dart';
import '../api/load_controller.dart';
import '../api/models.dart';
import '../api/open_secret.dart';
import '../api/secrets_browser.dart';
import '../l10n/app_localizations.dart';
import '../session/session.dart';
import '../ui/change_screen.dart';
import '../ui/dialogs.dart';
import '../ui/history_screen.dart';
import '../ui/message_view.dart';
import '../ui/secrets_screen.dart';
import 'app_theme.dart';
import 'paths.dart';
import 'shell.dart';

/// The portal: login screens without a session, the router with one.
class PortalApp extends StatefulWidget {
  const PortalApp({
    super.key,
    required this.session,
    required this.api,
    required this.seal,
    this.clipboard = _noClipboard,
    this.guard = _noGuard,
    this.themeMode = ThemeMode.system,
    this.clock = DateTime.now,
  });

  final Session session;
  final ApiClient api;
  final Seal seal;
  final UnloadGuard guard;
  final ClipboardBlock clipboard;
  final ThemeMode themeMode;
  final Clock clock;

  static void _noGuard({required bool ask}) {}
  static void _noClipboard({required bool block}) {}

  @override
  State<PortalApp> createState() => _PortalAppState();
}

class _PortalAppState extends State<PortalApp> {
  LoadController<SessionInfo>? _info;
  SecretsBrowser? _secrets;
  OpenSecret? _open;
  HistoryBrowser? _history;

  /// What the ended session has to say of a change.
  PendingChange _change = PendingChange.none;
  GoRouter? _router;
  late final Timer _idle;
  late final AppLifecycleListener _lifecycle;

  static const Duration _idleCheck = Duration(minutes: 1);

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_dropData);
    // A hidden tab may get no timer, so its return is checked too.
    _idle = Timer.periodic(_idleCheck, (_) => _endIfIdle());
    _lifecycle = AppLifecycleListener(onResume: _endIfIdle);
  }

  /// A change that is on its way is not cut off by time.
  void _endIfIdle() {
    if (widget.api.pending == PendingChange.none) widget.session.endIfExpired();
  }

  @override
  void dispose() {
    _idle.cancel();
    _lifecycle.dispose();
    widget.session.removeListener(_dropData);
    _router?.dispose();
    _info?.dispose();
    _secrets?.dispose();
    _open?.dispose();
    _history?.dispose();
    super.dispose();
  }

  /// Without a session nothing of the server or of a form stays in memory.
  void _dropData() {
    if (widget.session.phase == SessionPhase.signedIn) {
      _change = PendingChange.none;
      return;
    }
    if (widget.api.pending != PendingChange.none) _change = widget.api.pending;
    final GoRouter? router = _router;
    final LoadController<SessionInfo>? info = _info;
    final SecretsBrowser? secrets = _secrets;
    final OpenSecret? open = _open;
    final HistoryBrowser? history = _history;
    _history = null;
    _router = null;
    _info = null;
    _secrets = null;
    _open = null;
    // At once: the page leaves for the login before the next frame.
    widget.guard(ask: false);
    // After the frame that removes the widgets that listen to them.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      router?.dispose();
      info?.dispose();
      secrets?.dispose();
      open?.dispose();
      history?.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.session,
      builder: (BuildContext context, _) {
        if (widget.session.phase != SessionPhase.signedIn) {
          return PlainApp(themeMode: widget.themeMode, builder: _sessionScreen);
        }
        return MaterialApp.router(
          debugShowCheckedModeBanner: false,
          onGenerateTitle: (BuildContext context) =>
              AppLocalizations.of(context).appTitle,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: widget.themeMode,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: _router ??= _buildRouter(),
        );
      },
    );
  }

  Widget _sessionScreen(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final MessageAction signIn = MessageAction(
      l10n.signIn,
      widget.session.signIn,
    );
    // After a change that the end of the session cut.
    String noted(String message) => switch (_change) {
      PendingChange.none => message,
      PendingChange.inFlight => '$message\n\n${l10n.changeMayBeApplied}',
      PendingChange.refused => '$message\n\n${l10n.secretNotChanged}',
    };
    return switch (widget.session.phase) {
      SessionPhase.signedOut => MessageView(
        icon: Icons.logout,
        message: noted(l10n.signedOutMessage),
        primary: signIn,
      ),
      SessionPhase.ended => MessageView(
        icon: Icons.lock_clock_outlined,
        message: noted(l10n.sessionEndedMessage),
        primary: signIn,
      ),
      SessionPhase.loginFailed => MessageView(
        icon: Icons.error_outline,
        message: noted(l10n.loginFailedMessage),
        primary: signIn,
      ),
      // Starting, or leaving for the login or the logout.
      _ => Center(
        child: CircularProgressIndicator(semanticsLabel: l10n.loading),
      ),
    };
  }

  /// Signing out with something written asks first.
  Future<void> _signOut() async {
    final BuildContext? context =
        _router?.routerDelegate.navigatorKey.currentContext;
    if ((_open?.dirty ?? false) &&
        context != null &&
        !await confirmLeave(context)) {
      return;
    }
    await widget.session.signOut();
  }

  Widget _historyScreen(
    BuildContext context,
    LoadController<SessionInfo> info,
    HistoryBrowser history,
  ) {
    return ListenableBuilder(
      listenable: info,
      builder: (BuildContext context, _) => switch (info.state) {
        Loaded<SessionInfo>(:final SessionInfo data) => HistoryScreen(
          browser: history,
          accounts: data.accounts,
          onOpen: () => context.go(recordPath),
          onClose: () => context.go(historyPath),
        ),
        // The shell draws the rest.
        _ => const SizedBox.shrink(),
      },
    );
  }

  GoRouter _buildRouter() {
    final LoadController<SessionInfo> info = _info =
        LoadController<SessionInfo>(widget.api.info)..load();
    final SecretsBrowser secrets = _secrets = SecretsBrowser(widget.api);
    final OpenSecret open = _open = OpenSecret(widget.guard);
    final HistoryBrowser history = _history = HistoryBrowser(widget.api);
    // The screen and the menu go until the access is read again.
    void readAccessAgain() {
      history.forget();
      secrets.clear();
      info.load();
    }

    widget.api.onAccessRefused = () {
      open.close();
      readAccessAgain();
    };
    return GoRouter(
      // The session already put the screen to open in the address.
      initialLocation: widget.session.browser.location.fragment,
      overridePlatformDefaultLocation: true,
      onException: (_, _, GoRouter router) => router.go(secretsPath),
      refreshListenable: info,
      // No address carries anything, and an Auditor has only the history.
      redirect: (_, GoRouterState state) {
        final LoadState<SessionInfo> loaded = info.state;
        final String path =
            loaded is Loaded<SessionInfo> &&
                loaded.data.access == Access.auditor &&
                !state.uri.path.startsWith(historyPath)
            ? historyPath
            : state.uri.path;
        return '${state.uri}' == path ? null : path;
      },
      routes: <RouteBase>[
        ShellRoute(
          builder: (BuildContext context, GoRouterState state, Widget child) =>
              PortalShell(
                session: widget.session,
                info: info,
                open: open,
                path: state.uri.path,
                onDestination: context.go,
                onSignOut: _signOut,
                child: child,
              ),
          routes: <RouteBase>[
            GoRoute(
              path: secretsPath,
              builder: (BuildContext context, _) => ListenableBuilder(
                listenable: info,
                builder: (BuildContext context, _) => switch (info.state) {
                  Loaded<SessionInfo>(:final SessionInfo data) => SecretsScreen(
                    browser: secrets,
                    accounts: data.accounts,
                    clock: widget.clock,
                    onOpen: (SecretItem item) {
                      open.open(secrets.account!, item);
                      context.go(changePath);
                    },
                  ),
                  // The shell draws the rest.
                  _ => const SizedBox.shrink(),
                },
              ),
              routes: <RouteBase>[
                GoRoute(
                  path: 'change',
                  // A secret is only opened from the list.
                  redirect: (_, _) => open.item == null ? secretsPath : null,
                  onExit: (BuildContext context, _) async {
                    if (open.locked) return false;
                    if (open.dirty && !await confirmLeave(context)) {
                      return false;
                    }
                    // The list shows the date of the change.
                    if (open.done) secrets.reload();
                    return true;
                  },
                  builder: (BuildContext context, _) => ChangeScreen(
                    api: widget.api,
                    open: open,
                    seal: widget.seal,
                    onAccessRefused: readAccessAgain,
                    clipboard: widget.clipboard,
                    onBack: () => context.go(secretsPath),
                    onHistory: () => context.go(historyPath),
                    clock: widget.clock,
                  ),
                ),
              ],
            ),
            GoRoute(
              path: historyPath,
              // Entering it again asks for the records of now.
              onExit: (_, _) {
                history.forget();
                return true;
              },
              builder: (BuildContext context, _) =>
                  _historyScreen(context, info, history),
              routes: <RouteBase>[
                GoRoute(
                  path: 'record',
                  redirect: (_, _) =>
                      history.selected == null ? historyPath : null,
                  onExit: (_, _) {
                    history.open(null);
                    return true;
                  },
                  pageBuilder: (BuildContext context, _) => NoTransitionPage(
                    child: _historyScreen(context, info, history),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// An app without navigator, so it never rewrites the address: for the screens
/// without a session.
class PlainApp extends StatelessWidget {
  const PlainApp({
    super.key,
    required this.builder,
    this.themeMode = ThemeMode.system,
  });

  /// The portal before the login is connected: it only says that it is closed.
  const PlainApp.closed({super.key, this.themeMode = ThemeMode.system})
    : builder = _closed;

  /// `config.json` could not be used.
  PlainApp.unavailable({
    super.key,
    required VoidCallback onRetry,
    this.themeMode = ThemeMode.system,
  }) : builder = ((BuildContext context) {
         final AppLocalizations l10n = AppLocalizations.of(context);
         return MessageView(
           icon: Icons.error_outline,
           message: l10n.unexpectedError,
           primary: MessageAction(l10n.tryAgain, onRetry),
         );
       });

  static Widget _closed(BuildContext context) => MessageView(
    icon: Icons.lock_outline,
    message: AppLocalizations.of(context).closedMessage,
  );

  final WidgetBuilder builder;
  final ThemeMode themeMode;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (BuildContext context) =>
          AppLocalizations.of(context).appTitle,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (BuildContext context, _) => Scaffold(
        appBar: AppBar(title: Text(AppLocalizations.of(context).appTitle)),
        body: SafeArea(child: Builder(builder: builder)),
      ),
    );
  }
}
