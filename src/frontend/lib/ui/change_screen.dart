import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/change_rules.dart';
import '../api/load_controller.dart';
import '../api/models.dart';
import '../api/open_secret.dart';
import '../app/app_theme.dart';
import '../crypto/envelope.dart';
import '../l10n/app_localizations.dart';
import '../session/session.dart';
import 'labels.dart';
import 'masked_controller.dart';
import 'message_view.dart';
import 'result_view.dart';
import 'review_dialog.dart';

/// Encrypts a value for the portal, see `sealChange`.
typedef Seal = Future<Envelope> Function({
  required String context,
  required String value,
  required String publicKey,
});

/// The form of a new value and, once sent, its result.
class ChangeScreen extends StatefulWidget {
  const ChangeScreen({
    super.key,
    required this.api,
    required this.open,
    required this.seal,
    required this.onAccessRefused,
    required this.onBack,
    required this.onHistory,
  });

  final ApiClient api;
  final OpenSecret open;
  final Seal seal;
  final VoidCallback onAccessRefused;
  final VoidCallback onBack;
  final VoidCallback onHistory;

  @override
  State<ChangeScreen> createState() => _ChangeScreenState();
}

class _ChangeScreenState extends State<ChangeScreen> {
  static const double _formWidth = 640;

  late final Account _account = widget.open.account!;
  late final SecretItem _item = widget.open.item!;
  late final LoadController<SecretForm> _form = LoadController<SecretForm>(
    () => widget.api.secretForm(_account.slug, _item.secret),
  );
  final MaskedController _value = MaskedController();
  final TextEditingController _keyName = TextEditingController();
  final TextEditingController _reason = TextEditingController();
  ChangeWay _way = ChangeWay.text;

  /// The errors are shown once a review was asked.
  bool _checked = false;
  bool _cannotEncrypt = false;

  @override
  void initState() {
    super.initState();
    // A screen built again after the access was read shows the result only.
    if (!widget.open.done) _form.load();
    for (final TextEditingController field in <TextEditingController>[
      _value,
      _keyName,
      _reason,
    ]) {
      field.addListener(_written);
    }
  }

  @override
  void dispose() {
    // Nothing written outlives the screen.
    _value
      ..clear()
      ..dispose();
    _keyName.dispose();
    _reason.dispose();
    _form.dispose();
    // Last: clearing the value is a change that the listeners hear.
    widget.open.written(false);
    super.dispose();
  }

  void _written() => widget.open.written(
    _value.text.isNotEmpty ||
        _keyName.text.isNotEmpty ||
        _reason.text.isNotEmpty,
  );

  String? _valueError(AppLocalizations l10n) =>
      switch (valueProblem(_way, _value.text)) {
        null => null,
        EmptyValue() => l10n.enterValue,
        BrokenText() => l10n.brokenText,
        TooLarge() => l10n.valueTooLarge,
        NotAnObject() => l10n.jsonNotObject,
        InvalidJson(:final int line, :final int column) => l10n.jsonNotValid(
          line,
          column,
        ),
      };

  bool get _valid =>
      valueProblem(_way, _value.text) == null &&
      isReasonValid(_reason.text) &&
      isWellFormed(_reason.text) &&
      (_way != ChangeWay.key ||
          (_keyName.text.isNotEmpty && isWellFormed(_keyName.text)));

  Future<void> _review(SecretForm form) async {
    setState(() {
      _checked = true;
      _cannotEncrypt = false;
    });
    if (!_valid) return;
    final AppLocalizations l10n = AppLocalizations.of(context);
    widget.open.locked = true;
    final (ChangeOutcome?,)? sent = await showDialog<(ChangeOutcome?,)?>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ReviewDialog<(ChangeOutcome?,)?>(
        account: environmentMark(
          context,
          _account.environment,
          name: _account.name,
        ),
        secret: _item.name,
        way: switch (_way) {
          ChangeWay.text => l10n.wayText,
          ChangeWay.json => l10n.wayJson,
          ChangeWay.key => l10n.oneKeyOf(_keyName.text),
        },
        reason: _reason.text,
        onSend: () => _send(form),
      ),
    );
    widget.open.locked = false;
    // Null: back to the form.
    if (sent == null || !mounted) return;
    final ChangeOutcome? outcome = sent.$1;
    if (outcome == null) {
      setState(() => _cannotEncrypt = true);
      return;
    }
    widget.open.finished(outcome);
    setState(() {});
    if (outcome.checkAccess) widget.onAccessRefused();
  }

  /// The outcome, or nothing inside the record when the browser cannot
  /// encrypt. When the session ends the screen is gone and nothing is said.
  Future<(ChangeOutcome?,)?> _send(SecretForm form) async {
    try {
      final String changeId = newChangeId();
      // Renews the token when it is about to expire.
      await widget.api.session.idToken();
      if (!mounted) return null;
      final Envelope envelope = await widget.seal(
        context: ChangeContext(
          changeId: changeId,
          user: widget.api.session.subject,
          account: _account.slug,
          secret: form.secret,
          way: _way,
          keyName: _way == ChangeWay.key ? _keyName.text : null,
          expectedVersion: form.expectedVersion,
          reason: _reason.text,
          keyId: form.keyId,
        ).toText(),
        value: _value.text,
        publicKey: form.publicKey,
      );
      if (!mounted) return null;
      _value.clear();
      return (await widget.api.change(envelope, changeId),);
    } on CannotEncrypt {
      return (null,);
    } on SessionEnded {
      return null;
    } on Exception {
      // Before the request: nothing was sent.
      return (const ChangeOutcome.notChanged(null),);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ChangeOutcome? outcome = widget.open.outcome;
    if (outcome != null) {
      return ResultView(
        outcome: outcome,
        secret: _item.name,
        onBack: widget.onBack,
        onHistory: widget.onHistory,
      );
    }
    final AppLocalizations l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: _form,
      builder: (BuildContext context, _) => switch (_form.state) {
        Loading<SecretForm>() => Center(
          child: CircularProgressIndicator(semanticsLabel: l10n.loading),
        ),
        Failed<SecretForm>(:final failure) => FailureView(
          failure: failure,
          onRetry: _form.load,
        ),
        Loaded<SecretForm>(:final SecretForm data) =>
          data.whyNot == null
              ? _fields(context, data)
              : MessageView(
                  icon: Icons.block,
                  message: whyNotText(l10n, data.whyNot!),
                  primary: MessageAction(l10n.backToSecrets, widget.onBack),
                ),
      },
    );
  }

  Widget _fields(BuildContext context, SecretForm form) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    const SizedBox gap = SizedBox(height: AppSpacing.md);
    // A secret without a value has no keys yet.
    final List<(ChangeWay, String)> ways = <(ChangeWay, String)>[
      (ChangeWay.text, l10n.wayText),
      (ChangeWay.json, l10n.wayJson),
      if (form.expectedVersion != null) (ChangeWay.key, l10n.wayKey),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _formWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              environmentMark(
                context,
                _account.environment,
                name: _account.name,
              ),
              gap,
              Text(l10n.currentValueHidden),
              gap,
              Text(l10n.whatToChange),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: <Widget>[
                  for (final (ChangeWay way, String label) in ways)
                    ChoiceChip(
                      label: Text(label),
                      selected: _way == way,
                      onSelected: (_) => setState(() => _way = way),
                    ),
                ],
              ),
              gap,
              if (_way == ChangeWay.key) ...<Widget>[
                TextField(
                  key: const ValueKey<String>('key name'),
                  controller: _keyName,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: l10n.keyName,
                    border: const OutlineInputBorder(),
                    errorText: !_checked
                        ? null
                        : _keyName.text.isEmpty
                        ? l10n.enterKeyName
                        : isWellFormed(_keyName.text)
                        ? null
                        : l10n.brokenText,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                gap,
              ],
              TextField(
                key: const ValueKey<String>('value'),
                controller: _value,
                minLines: _way == ChangeWay.key ? 1 : 4,
                maxLines: _way == ChangeWay.key ? 1 : 10,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                smartDashesType: SmartDashesType.disabled,
                smartQuotesType: SmartQuotesType.disabled,
                spellCheckConfiguration:
                    const SpellCheckConfiguration.disabled(),
                autofillHints: null,
                decoration: InputDecoration(
                  labelText: l10n.newValue,
                  alignLabelWithHint: true,
                  border: const OutlineInputBorder(),
                  errorMaxLines: 3,
                  errorText: _checked ? _valueError(l10n) : null,
                  suffixIcon: IconButton(
                    tooltip: _value.hidden ? l10n.showValue : l10n.hideValue,
                    icon: Icon(
                      _value.hidden
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _value.hidden = !_value.hidden),
                  ),
                ),
                onChanged: (_) => setState(() {}),
              ),
              gap,
              TextField(
                key: const ValueKey<String>('reason'),
                controller: _reason,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: l10n.reason,
                  alignLabelWithHint: true,
                  border: const OutlineInputBorder(),
                  helperText: l10n.reasonHelp,
                  helperMaxLines: 4,
                  errorMaxLines: 4,
                  errorText: !_checked
                      ? null
                      : !isReasonValid(_reason.text)
                      ? l10n.enterReason
                      : isWellFormed(_reason.text)
                      ? null
                      : l10n.brokenText,
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (_cannotEncrypt) ...<Widget>[
                gap,
                Semantics(
                  liveRegion: true,
                  child: MarkLine(
                    l10n.cannotEncrypt,
                    icon: Icons.error_outline,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
              gap,
              Wrap(
                alignment: WrapAlignment.end,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: <Widget>[
                  TextButton(
                    onPressed: widget.onBack,
                    child: Text(l10n.cancel),
                  ),
                  FilledButton(
                    onPressed: () => _review(form),
                    child: Text(l10n.reviewChange),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
