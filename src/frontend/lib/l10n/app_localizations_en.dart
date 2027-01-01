// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Secrets portal';

  @override
  String get closedMessage => 'The portal is not open yet.';

  @override
  String get unexpectedError => 'Something went wrong.';

  @override
  String get tryAgain => 'Try again';
}
