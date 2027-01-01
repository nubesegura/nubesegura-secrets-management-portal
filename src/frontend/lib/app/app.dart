import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/load_controller.dart';
import '../api/models.dart';
import '../api/open_secret.dart';
import '../api/secrets_browser.dart';
import '../l10n/app_localizations.dart';
import '../session/session.dart';
import '../ui/change_screen.dart';
import '../ui/dialogs.dart';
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
    this.guard = _noGuard,
    this.themeMode = ThemeMode.system,
  });

  final Session session;
  final ApiClient api;
  final Seal seal;
  final UnloadGuard guard;
  final ThemeMode themeMode;

  static void _noGuard({required bool ask}) {}

  @override
  State<PortalApp> createState() => _PortalAppState();
}

class _PortalAppState extends State<PortalApp> {
  LoadController<SessionInfo>? _info;
  SecretsBrowser? _secrets;
  OpenSecret? _open;
  GoRouter? _router;
  late final Timer _idle;
  late final AppLifecycleListener _lifecycle;

  static const Duration _idleCheck = Duration(minutes: 1);

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_dropData);
    // A hidden tab may get no timer, so its return is checked too.
    _idle = Timer.periodic(_idleCheck, (_) => widget.session.endIfExpired());
    _lifecycle = AppLifecycleListener(onResume: widget.session.endIfExpired);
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
    super.dispose();
  }

  /// Without a session nothing of the server or of a form stays in memory.
  void _dropData() {
    if (widget.session.phase == SessionPhase.signedIn) return;
    final GoRouter? router = _router;
    final LoadController<SessionInfo>? info = _info;
    final SecretsBrowser? secrets = _secrets;
    final OpenSecret? open = _open;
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
    return switch (widget.session.phase) {
      SessionPhase.signedOut => MessageView(
        icon: Icons.logout,
        message: l10n.signedOutMessage,
        primary: signIn,
      ),
      SessionPhase.ended => MessageView(
        icon: Icons.lock_clock_outlined,
        message: l10n.sessionEndedMessage,
        primary: signIn,
      ),
      SessionPhase.loginFailed => MessageView(
        icon: Icons.error_outline,
        message: l10n.loginFailedMessage,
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

  GoRouter _buildRouter() {
    final LoadController<SessionInfo> info = _info =
        LoadController<SessionInfo>(widget.api.info)..load();
    final SecretsBrowser secrets = _secrets = SecretsBrowser(widget.api);
    final OpenSecret open = _open = OpenSecret(widget.guard);
    // The screen and the menu go until the access is read again.
    void readAccessAgain() {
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
                loaded.data.access == Access.auditor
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
                    onBack: () => context.go(secretsPath),
                    onHistory: () => context.go(historyPath),
                  ),
                ),
              ],
            ),
            GoRoute(path: historyPath, builder: (_, _) => const _NotBuilt()),
          ],
        ),
      ],
    );
  }
}

/// The place of a screen that this version does not have yet.
class _NotBuilt extends StatelessWidget {
  const _NotBuilt();

  @override
  Widget build(BuildContext context) {
    return MessageView(
      icon: Icons.construction_outlined,
      message: AppLocalizations.of(context).pageNotAvailableMessage,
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
