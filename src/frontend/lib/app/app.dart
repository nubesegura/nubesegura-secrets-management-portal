import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/age.dart';
import '../api/api_client.dart';
import '../api/history_browser.dart';
import '../api/load_controller.dart';
import '../api/models.dart';
import '../api/open_secret.dart';
import '../api/renewal_models.dart';
import '../api/renewals_browser.dart';
import '../api/secrets_browser.dart';
import '../l10n/app_localizations.dart';
import '../session/session.dart';
import '../ui/change_screen.dart';
import '../ui/dialogs.dart';
import '../ui/history_screen.dart';
import '../ui/message_view.dart';
import '../ui/remove_dialog.dart';
import '../ui/renew_dialog.dart';
import '../ui/renewal_form.dart';
import '../ui/renewals_screen.dart';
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
  RenewalsBrowser? _renewals;

  /// What the ended session has to say of a change.
  PendingChange _change = PendingChange.none;
  GoRouter? _router;
  VoidCallback? _readAccessAgain;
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
    _renewals?.dispose();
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
    final RenewalsBrowser? renewals = _renewals;
    _history = null;
    _renewals = null;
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
      renewals?.dispose();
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
      PendingChange.editInFlight => '$message\n\n${l10n.editMayBeSaved}',
      PendingChange.editRefused => '$message\n\n${l10n.nothingSaved}',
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
    final bool change = _open?.dirty ?? false;
    final bool edit = _renewals?.dirty ?? false;
    if ((change || edit) &&
        context != null &&
        !await confirmLeave(
          context,
          title: edit ? AppLocalizations.of(context).leaveFormTitle : null,
        )) {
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

  Widget _renewalsScreen(
    BuildContext context,
    LoadController<SessionInfo> info,
    RenewalsBrowser renewals,
    OpenSecret open, {
    required bool showEntry,
  }) {
    return ListenableBuilder(
      listenable: info,
      builder: (BuildContext context, _) => switch (info.state) {
        Loaded<SessionInfo>(:final SessionInfo data) => RenewalsScreen(
          browser: renewals,
          accounts: data.accounts,
          canEdit: data.access.changesSecrets,
          showEntry: showEntry,
          onOpen: () => context.go(renewalEntryPath),
          onClose: () => context.go(renewalsPath),
          onRegister: () {
            renewals.quiet();
            context.go(renewalRegisterPath);
          },
          onEdit: () {
            renewals.quiet();
            context.go(renewalEditPath);
          },
          onChange: (RenewalEntry entry) {
            renewals.quiet();
            open.open(
              data.accounts.firstWhere((Account a) => a.slug == entry.account),
              renewals.secretOf(entry),
            );
            context.go(renewalChangePath);
          },
          onRenew: (RenewalEntry entry) => _renew(context, renewals, entry),
          onRemove: (RenewalEntry entry) => _remove(context, renewals, entry),
        ),
        // The shell draws the rest.
        _ => const SizedBox.shrink(),
      },
    );
  }

  Future<void> _remove(
    BuildContext context,
    RenewalsBrowser renewals,
    RenewalEntry entry,
  ) => _ask(
    context,
    renewals,
    (GoRouteInformationProvider address) =>
        RemoveDialog(browser: renewals, entry: entry, address: address),
    onSaved: (ScaffoldMessengerState messenger, AppLocalizations l10n) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.entryRemoved)));
      GoRouter.of(context).go(renewalsPath);
    },
  );

  Future<void> _renew(
    BuildContext context,
    RenewalsBrowser renewals,
    RenewalEntry entry,
  ) => _ask(
    context,
    renewals,
    (GoRouteInformationProvider address) =>
        RenewDialog(browser: renewals, entry: entry, address: address),
    onSaved: (ScaffoldMessengerState messenger, AppLocalizations l10n) =>
        messenger.showSnackBar(SnackBar(content: Text(l10n.renewalSaved))),
  );

  /// Shows a question about the open entry and follows what came of it.
  Future<void> _ask(
    BuildContext context,
    RenewalsBrowser renewals,
    Widget Function(GoRouteInformationProvider address) question, {
    required void Function(ScaffoldMessengerState, AppLocalizations) onSaved,
  }) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final GoRouter router = GoRouter.of(context);
    final EditOutcome? outcome = await showDialog<EditOutcome>(
      context: context,
      barrierDismissible: false,
      builder: (_) => question(router.routeInformationProvider),
    );
    // Null: cancelled. Without a session there is nothing to show.
    if (outcome == null || !identical(renewals, _renewals)) return;
    if (outcome is EditSaved) {
      onSaved(messenger, l10n);
    } else if (outcome case EditNotSaved(checkAccess: true)) {
      _readAccessAgain?.call();
    } else if (renewals.selected == null) {
      // The entry may be gone when the register was read again.
      router.go(renewalsPath);
    }
  }

  static bool _always() => true;

  /// The form of a new value, reached from the list or from an entry.
  GoRoute _changeRoute({
    required String from,
    bool Function() allowed = _always,
    required OpenSecret open,
    required VoidCallback readAccessAgain,
    required VoidCallback onLeft,
    required void Function(BuildContext) onBack,
    required String Function(AppLocalizations) backLabel,
  }) {
    return GoRoute(
      path: 'change',
      // A secret is only opened from the list or from an entry.
      redirect: (_, _) => open.item != null && allowed() ? null : from,
      onExit: (BuildContext context, _) async {
        if (open.locked) return false;
        if (open.dirty && !await confirmLeave(context)) return false;
        if (open.done) onLeft();
        return true;
      },
      builder: (BuildContext context, _) => ChangeScreen(
        api: widget.api,
        open: open,
        seal: widget.seal,
        onAccessRefused: readAccessAgain,
        clipboard: widget.clipboard,
        backLabel: backLabel(AppLocalizations.of(context)),
        onBack: () => onBack(context),
        onHistory: () => context.go(historyPath),
        clock: widget.clock,
      ),
    );
  }

  /// Register or edit: leaving with something written asks first.
  GoRoute _formRoute(
    String path, {
    required LoadController<SessionInfo> info,
    required RenewalsBrowser renewals,
    required bool edits,
  }) {
    final String back = edits ? renewalEntryPath : renewalsPath;
    // Only reached from the register, which gives the day and the entry.
    bool ready() =>
        renewals.data != null && (!edits || renewals.selected != null);
    String? refused() {
      if (!ready()) return renewalsPath;
      if (!edits) return renewals.canRegister ? null : renewalsPath;
      // Also by a typed address: a certain mark leaves only "Remove".
      return renewals.onlyRemove(renewals.selected!) ? renewalEntryPath : null;
    }

    return GoRoute(
      path: path,
      redirect: (_, _) => refused(),
      onExit: (BuildContext context, _) async {
        if (renewals.locked) return false;
        return !renewals.dirty ||
            await confirmLeave(
              context,
              title: AppLocalizations.of(context).leaveFormTitle,
            );
      },
      builder: (BuildContext context, _) {
        // Taken once: reading the register again must not empty the form.
        final RenewalEntry? entry = edits ? renewals.selected : null;
        return ListenableBuilder(
          listenable: info,
          builder: (BuildContext context, _) => switch (info.state) {
            Loaded<SessionInfo>(:final SessionInfo data) when ready() =>
              RenewalForm(
                browser: renewals,
                accounts: data.accounts,
                entry: entry,
                // The entry may be gone when the register was read again.
                onDone: () =>
                    context.go(renewals.selected == null ? renewalsPath : back),
                onCancel: () => context.go(back),
                onAccessRefused: () => _readAccessAgain?.call(),
              ),
            _ => const SizedBox.shrink(),
          },
        );
      },
    );
  }

  GoRouter _buildRouter() {
    final LoadController<SessionInfo> info = _info =
        LoadController<SessionInfo>(widget.api.info)..load();
    final SecretsBrowser secrets = _secrets = SecretsBrowser(widget.api);
    final OpenSecret open = _open = OpenSecret(widget.guard);
    final HistoryBrowser history = _history = HistoryBrowser(widget.api);
    final RenewalsBrowser renewals = _renewals = RenewalsBrowser(
      widget.api,
      widget.guard,
    );
    // The screen and the menu go until the access is read again.
    void readAccessAgain() {
      history.forget();
      renewals.forget();
      secrets.clear();
      info.load();
    }

    // The list and the register show the date of a change.
    void changed() {
      secrets.reload();
      if (renewals.data != null) renewals.reload();
    }

    _readAccessAgain = readAccessAgain;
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
      // No address carries anything. An Auditor reads the history, which stays
      // its first screen, and the register.
      redirect: (_, GoRouterState state) {
        final LoadState<SessionInfo> loaded = info.state;
        final String asked = state.uri.path;
        final bool reads =
            asked.startsWith(historyPath) ||
            asked == renewalsPath ||
            asked == renewalEntryPath;
        final String path =
            loaded is Loaded<SessionInfo> &&
                loaded.data.access == Access.auditor &&
                !reads
            ? historyPath
            : asked;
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
                _changeRoute(
                  from: secretsPath,
                  open: open,
                  readAccessAgain: readAccessAgain,
                  onLeft: changed,
                  onBack: (BuildContext context) => context.go(secretsPath),
                  backLabel: (AppLocalizations l10n) => l10n.backToSecrets,
                ),
              ],
            ),
            GoRoute(
              path: renewalsPath,
              // Entering it again reads the register of now.
              onExit: (_, _) {
                renewals.forget();
                return true;
              },
              builder: (BuildContext context, _) => _renewalsScreen(
                context,
                info,
                renewals,
                open,
                showEntry: false,
              ),
              routes: <RouteBase>[
                GoRoute(
                  path: 'entry',
                  redirect: (_, _) =>
                      renewals.selected == null ? renewalsPath : null,
                  // A removal on its way keeps its page.
                  onExit: (_, _) => !renewals.locked,
                  pageBuilder: (BuildContext context, _) => NoTransitionPage(
                    child: _renewalsScreen(
                      context,
                      info,
                      renewals,
                      open,
                      showEntry: true,
                    ),
                  ),
                ),
                _changeRoute(
                  from: renewalsPath,
                  // The address alone opens only the secret of the open
                  // entry. A result stays when the access is read again.
                  allowed: () {
                    final RenewalEntry? entry = renewals.selected;
                    return open.done ||
                        entry != null &&
                            !renewals.onlyRemove(entry) &&
                            entry.account == open.account!.slug &&
                            entry.secret == open.item!.secret;
                  },
                  open: open,
                  readAccessAgain: readAccessAgain,
                  onLeft: changed,
                  onBack: (BuildContext context) => context.go(
                    renewals.selected == null ? renewalsPath : renewalEntryPath,
                  ),
                  backLabel: (AppLocalizations l10n) => l10n.backToRenewal,
                ),
                _formRoute(
                  'register',
                  info: info,
                  renewals: renewals,
                  edits: false,
                ),
                _formRoute('edit', info: info, renewals: renewals, edits: true),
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
