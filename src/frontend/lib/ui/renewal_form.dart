import 'package:material_ui/material_ui.dart';

import '../api/load_controller.dart';
import '../api/models.dart';
import '../api/renewal_models.dart';
import '../api/renewals_browser.dart';
import '../app/app_theme.dart';
import '../crypto/envelope.dart';
import '../l10n/app_localizations.dart';
import '../session/session.dart';
import 'labels.dart';
import 'reason_field.dart';

/// Registers a secret, or edits the [entry] that is given. The name of a
/// secret is always chosen from the list, never typed.
class RenewalForm extends StatefulWidget {
  const RenewalForm({
    super.key,
    required this.browser,
    required this.accounts,
    required this.entry,
    required this.onDone,
    required this.onCancel,
    required this.onAccessRefused,
  });

  final RenewalsBrowser browser;
  final List<Account> accounts;

  /// Null to register.
  final RenewalEntry? entry;

  /// Called once the register was read again, or may hold the edit.
  final VoidCallback onDone;
  final VoidCallback onCancel;
  final VoidCallback onAccessRefused;

  @override
  State<RenewalForm> createState() => _RenewalFormState();
}

class _RenewalFormState extends State<RenewalForm> {
  static const double _formWidth = 640;
  static const int _firstPeriod = 90;

  late final RenewalEntry? _entry = widget.entry;

  /// The day of the server, never the one of the computer.
  late final DateTime _today = widget.browser.data!.today;
  late int _period = _entry?.periodDays ?? _firstPeriod;
  late final String _firstDate = formatDay(
    _entry?.nextDate ?? proposedDate(_today, _firstPeriod, today: _today),
  );
  late final TextEditingController _date = TextEditingController(
    text: _firstDate,
  );
  final TextEditingController _reason = TextEditingController();
  final FocusNode _accountFocus = FocusNode();
  final FocusNode _secretFocus = FocusNode();
  final FocusNode _dateFocus = FocusNode();
  final FocusNode _reasonFocus = FocusNode();

  Account? _account;
  LoadController<SecretList>? _secrets;
  SecretItem? _secret;

  /// The errors are shown once a save was asked.
  bool _checked = false;
  bool _sending = false;
  String? _refusal;

  /// Advances when a choice is dropped, so the field is drawn again.
  int _dropped = 0;

  @override
  void dispose() {
    widget.browser.written(false);
    _secrets?.dispose();
    _date.dispose();
    _reason.dispose();
    _accountFocus.dispose();
    _secretFocus.dispose();
    _dateFocus.dispose();
    _reasonFocus.dispose();
    super.dispose();
  }

  void _changed() {
    widget.browser.written(
      _account != null ||
          _period != (_entry?.periodDays ?? _firstPeriod) ||
          _date.text != _firstDate ||
          _reason.text.isNotEmpty,
    );
    setState(() {});
  }

  void _choosePeriod(int period) {
    // The same period keeps what was written.
    if (period == _period) return;
    _period = period;
    // A new period proposes its date again; it can still be adjusted.
    _date.text = formatDay(
      proposedDate(_entry?.startDay ?? _today, period, today: _today),
    );
    _changed();
  }

  void _chooseAccount(String? slug) {
    _account = widget.accounts.firstWhere((Account a) => a.slug == slug);
    _secret = null;
    _secrets?.dispose();
    final String chosen = _account!.slug;
    _secrets = LoadController<SecretList>(
      () => widget.browser.api.secrets(chosen),
    )..load();
    _changed();
  }

  DateTime? get _validDate {
    final DateTime? date = parseTypedDay(_date.text);
    return date != null && isDateAllowed(date, _today) ? date : null;
  }

  String _dateError(AppLocalizations l10n) => parseTypedDay(_date.text) == null
      ? l10n.dateNotRead
      : l10n.dateOutOfRange;

  Future<void> _pickDate() async {
    // The calendar of the picker works with local days.
    DateTime local(DateTime day) => DateTime(day.year, day.month, day.day);
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: local(_validDate ?? _today),
      firstDate: local(_today),
      lastDate: local(_today.add(const Duration(days: maxDaysAhead))),
      currentDate: local(_today),
    );
    if (picked == null || !mounted) return;
    _date.text = formatDay(DateTime.utc(picked.year, picked.month, picked.day));
    _changed();
  }

  /// The first field that is wrong, or null.
  FocusNode? get _wrong {
    if (_entry == null && _account == null) return _accountFocus;
    if (_entry == null && _secret == null) return _secretFocus;
    if (_validDate == null) return _dateFocus;
    if (_entry != null && !isEditReasonValid(_reason.text)) {
      return _reasonFocus;
    }
    return null;
  }

  Future<void> _save() async {
    // A second press before the next frame sends nothing.
    if (_sending) return;
    final AppLocalizations l10n = AppLocalizations.of(context);
    setState(() => _checked = true);
    if (_wrong case final FocusNode node) {
      node.requestFocus();
      return;
    }
    final RenewalEntry? entry = _entry;
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final EditOutcome outcome;
    try {
      outcome = await widget.browser.send(
        RenewalEdit(
          editId: newChangeId(),
          action: entry == null ? EditAction.register : EditAction.edit,
          account: entry?.account ?? _account!.slug,
          secret: entry?.secret ?? _secret!.secret,
          version: entry?.version,
          periodDays: _period,
          nextDate: _validDate,
          reason: entry == null ? null : _reason.text,
        ),
      );
    } on SessionEnded {
      return;
    }
    if (!mounted) return;
    switch (outcome) {
      case EditSaved():
        widget.browser.written(false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.renewalSaved)));
        widget.onDone();
      case EditNotConfirmed():
      case EditNotSaved(code: 'changed_meanwhile'):
        widget.browser.written(false);
        widget.onDone();
      case EditNotSaved(:final String? code, :final bool checkAccess):
        setState(() {
          _sending = false;
          _refusal = editRefusalText(l10n, code);
          if (code == 'already_registered') {
            _secret = null;
            _dropped++;
          }
        });
        if (checkAccess) {
          widget.browser.written(false);
          widget.onAccessRefused();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final RenewalEntry? entry = _entry;
    const SizedBox gap = SizedBox(height: AppSpacing.md);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _formWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (entry == null)
                ..._choice(context)
              else ...<Widget>[
                Text(
                  entry.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(entryAccountText(widget.accounts, entry)),
                environmentMark(context, entry.environment),
              ],
              gap,
              Text(l10n.renewEvery),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: <Widget>[
                  for (final int period in renewalPeriods)
                    ChoiceChip(
                      label: Text('$period'),
                      selected: _period == period,
                      onSelected: (_) => _choosePeriod(period),
                    ),
                ],
              ),
              gap,
              KeyedSubtree(
                key: const ValueKey<String>('next date'),
                child: TextField(
                  controller: _date,
                  focusNode: _dateFocus,
                  keyboardType: TextInputType.datetime,
                  decoration: InputDecoration(
                    labelText: l10n.nextDate,
                    helperText: entry == null
                        ? l10n.dateHelp
                        : l10n.editDateHelp,
                    helperMaxLines: 3,
                    errorMaxLines: 4,
                    errorText: _checked && _validDate == null
                        ? _dateError(l10n)
                        : null,
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: l10n.pickDate,
                      icon: const Icon(Icons.calendar_today),
                      onPressed: _pickDate,
                    ),
                  ),
                  onChanged: (_) => _changed(),
                  onSubmitted: (_) => _save(),
                ),
              ),
              if (entry != null) ...<Widget>[
                gap,
                ReasonField(
                  controller: _reason,
                  focusNode: _reasonFocus,
                  checked: _checked,
                  onChanged: (_) => _changed(),
                ),
              ],
              if (_refusal case final String refusal) ...<Widget>[
                gap,
                ErrorLine(refusal),
              ],
              if (_sending) ...<Widget>[
                gap,
                LinearProgressIndicator(semanticsLabel: l10n.saving),
              ],
              gap,
              Wrap(
                alignment: WrapAlignment.end,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: <Widget>[
                  TextButton(
                    onPressed: _sending ? null : widget.onCancel,
                    child: Text(l10n.cancel),
                  ),
                  FilledButton(
                    onPressed: _sending ? null : _save,
                    child: Text(l10n.save),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The account and one of the secrets that the portal lists there.
  List<Widget> _choice(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final LoadController<SecretList>? secrets = _secrets;
    return <Widget>[
      DropdownButtonFormField<String>(
        key: const ValueKey<String>('account'),
        focusNode: _accountFocus,
        initialValue: _account?.slug,
        isExpanded: true,
        isDense: false,
        itemHeight: null,
        selectedItemBuilder: (BuildContext context) => <Widget>[
          for (final Account a in widget.accounts) chosenText(accountText(a)),
        ],
        decoration: InputDecoration(
          labelText: l10n.accountLabel,
          border: const OutlineInputBorder(),
          errorText: _checked && _account == null ? l10n.chooseAccount : null,
        ),
        items: <DropdownMenuItem<String>>[
          for (final Account a in widget.accounts)
            DropdownMenuItem<String>(
              value: a.slug,
              child: Text(accountText(a)),
            ),
        ],
        onChanged: _chooseAccount,
      ),
      if (_account case final Account account) ...<Widget>[
        const SizedBox(height: AppSpacing.sm),
        environmentMark(context, account.environment),
      ],
      if (secrets != null) ...<Widget>[
        const SizedBox(height: AppSpacing.md),
        ListenableBuilder(
          listenable: secrets,
          builder: (BuildContext context, _) => switch (secrets.state) {
            Loading<SecretList>() => Center(
              child: CircularProgressIndicator(semanticsLabel: l10n.loading),
            ),
            Failed<SecretList>(:final failure) => FailureView(
              failure: failure,
              onRetry: secrets.load,
            ),
            Loaded<SecretList>(:final SecretList data) => _secretChoice(
              context,
              data,
            ),
          },
        ),
      ],
    ];
  }

  Widget _secretChoice(BuildContext context, SecretList list) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Set<String> registered = <String>{
      for (final RenewalEntry e
          in widget.browser.data?.entries ?? const <RenewalEntry>[])
        if (e.account == _account!.slug) e.secret,
    };
    String? why(SecretItem s) => registered.contains(s.secret)
        ? l10n.alreadyRegisteredOption
        : s.whyNot == null
        ? null
        : whyNotText(l10n, s.whyNot!);
    final List<(SecretItem, String?)> options = <(SecretItem, String?)>[
      for (final SecretItem s in list.secrets) (s, why(s)),
    ];
    final bool noneLeft = options.every(
      ((SecretItem, String?) o) => o.$2 != null,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (!list.complete) ...<Widget>[
          MarkLine.warning(context, l10n.partialList),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (noneLeft) ...<Widget>[
          Text(l10n.noSecretLeft),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (options.isNotEmpty)
          KeyedSubtree(
            key: const ValueKey<String>('secret'),
            child: DropdownButtonFormField<String>(
              // Another account, or a dropped choice, is another field.
              key: ValueKey<String>('${_account!.slug} $_dropped'),
              focusNode: _secretFocus,
              initialValue: _secret?.secret,
              isExpanded: true,
              isDense: false,
              itemHeight: null,
              selectedItemBuilder: (BuildContext context) => <Widget>[
                for (final (SecretItem s, String? _) in options)
                  chosenText(s.name),
              ],
              decoration: InputDecoration(
                labelText: l10n.secretLabel,
                border: const OutlineInputBorder(),
                errorText: _checked && _secret == null
                    ? l10n.chooseSecret
                    : null,
              ),
              items: <DropdownMenuItem<String>>[
                for (final (SecretItem s, String? reason) in options)
                  DropdownMenuItem<String>(
                    value: s.secret,
                    enabled: reason == null,
                    child: Text(
                      reason == null
                          ? s.name
                          : l10n.secretOption(s.name, reason),
                      style: reason == null
                          ? null
                          : TextStyle(color: Theme.of(context).disabledColor),
                    ),
                  ),
              ],
              onChanged: (String? chosen) {
                _secret = list.secrets.firstWhere(
                  (SecretItem s) => s.secret == chosen,
                );
                _changed();
              },
            ),
          ),
      ],
    );
  }
}
