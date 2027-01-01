import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Secrets portal'**
  String get appTitle;

  /// No description provided for @navSecrets.
  ///
  /// In en, this message translates to:
  /// **'Secrets'**
  String get navSecrets;

  /// No description provided for @navHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get navHistory;

  /// No description provided for @account.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get account;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signIn;

  /// No description provided for @loading.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get loading;

  /// No description provided for @closedMessage.
  ///
  /// In en, this message translates to:
  /// **'The portal is not open yet.'**
  String get closedMessage;

  /// No description provided for @signedOutMessage.
  ///
  /// In en, this message translates to:
  /// **'You are signed out.'**
  String get signedOutMessage;

  /// No description provided for @sessionEndedMessage.
  ///
  /// In en, this message translates to:
  /// **'Your session ended. Sign in to continue.'**
  String get sessionEndedMessage;

  /// No description provided for @loginFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'Login failed. Try again.'**
  String get loginFailedMessage;

  /// No description provided for @noGroupMessage.
  ///
  /// In en, this message translates to:
  /// **'Your user has no access to this portal. Contact SecOps.'**
  String get noGroupMessage;

  /// No description provided for @accessNotVerifiedMessage.
  ///
  /// In en, this message translates to:
  /// **'Your access could not be verified.'**
  String get accessNotVerifiedMessage;

  /// No description provided for @pageNotAvailableMessage.
  ///
  /// In en, this message translates to:
  /// **'This page is not available yet.'**
  String get pageNotAvailableMessage;

  /// No description provided for @tooManyRequests.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Try again in a moment.'**
  String get tooManyRequests;

  /// No description provided for @unexpectedError.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong.'**
  String get unexpectedError;

  /// No description provided for @unexpectedErrorReference.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Reference: {reference}'**
  String unexpectedErrorReference(String reference);

  /// No description provided for @tryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tryAgain;

  /// No description provided for @practiceStrip.
  ///
  /// In en, this message translates to:
  /// **'Practice secrets. No real account is connected.'**
  String get practiceStrip;

  /// No description provided for @development.
  ///
  /// In en, this message translates to:
  /// **'Development'**
  String get development;

  /// No description provided for @production.
  ///
  /// In en, this message translates to:
  /// **'Production'**
  String get production;

  /// No description provided for @practice.
  ///
  /// In en, this message translates to:
  /// **'Practice'**
  String get practice;

  /// No description provided for @accountLabel.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountLabel;

  /// No description provided for @chooseAccount.
  ///
  /// In en, this message translates to:
  /// **'Choose an account'**
  String get chooseAccount;

  /// No description provided for @searchByName.
  ///
  /// In en, this message translates to:
  /// **'Search by name'**
  String get searchByName;

  /// No description provided for @columnName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get columnName;

  /// No description provided for @columnDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get columnDescription;

  /// No description provided for @columnLastChange.
  ///
  /// In en, this message translates to:
  /// **'Last change'**
  String get columnLastChange;

  /// No description provided for @lastChange.
  ///
  /// In en, this message translates to:
  /// **'Last change {date}'**
  String lastChange(String date);

  /// No description provided for @noSecrets.
  ///
  /// In en, this message translates to:
  /// **'This account has no enabled secrets. The team that owns a secret enables it with a tag.'**
  String get noSecrets;

  /// No description provided for @noMatches.
  ///
  /// In en, this message translates to:
  /// **'No secrets match your search.'**
  String get noMatches;

  /// No description provided for @partialList.
  ///
  /// In en, this message translates to:
  /// **'The list is partial. Not all the secrets of this account are shown.'**
  String get partialList;

  /// No description provided for @accountNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'This account is not available now.'**
  String get accountNotAvailable;

  /// No description provided for @whyRotates.
  ///
  /// In en, this message translates to:
  /// **'Rotates automatically: not changeable here'**
  String get whyRotates;

  /// No description provided for @whyManaged.
  ///
  /// In en, this message translates to:
  /// **'Managed by another AWS service: not changeable here'**
  String get whyManaged;

  /// No description provided for @whyReplica.
  ///
  /// In en, this message translates to:
  /// **'Copy of another Region: not changeable here'**
  String get whyReplica;

  /// No description provided for @secretNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'This secret is not available in the portal.'**
  String get secretNotAvailable;

  /// No description provided for @currentValueHidden.
  ///
  /// In en, this message translates to:
  /// **'The current value is never shown.'**
  String get currentValueHidden;

  /// No description provided for @whatToChange.
  ///
  /// In en, this message translates to:
  /// **'What do you want to change?'**
  String get whatToChange;

  /// No description provided for @wayText.
  ///
  /// In en, this message translates to:
  /// **'Plain text'**
  String get wayText;

  /// No description provided for @wayJson.
  ///
  /// In en, this message translates to:
  /// **'Whole JSON'**
  String get wayJson;

  /// No description provided for @wayKey.
  ///
  /// In en, this message translates to:
  /// **'One key'**
  String get wayKey;

  /// No description provided for @keyName.
  ///
  /// In en, this message translates to:
  /// **'Key name'**
  String get keyName;

  /// No description provided for @newValue.
  ///
  /// In en, this message translates to:
  /// **'New value'**
  String get newValue;

  /// No description provided for @reason.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get reason;

  /// No description provided for @reasonHelp.
  ///
  /// In en, this message translates to:
  /// **'Visible in the history. Do not write the value here.'**
  String get reasonHelp;

  /// No description provided for @showValue.
  ///
  /// In en, this message translates to:
  /// **'Show what I write'**
  String get showValue;

  /// No description provided for @hideValue.
  ///
  /// In en, this message translates to:
  /// **'Hide what I write'**
  String get hideValue;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @reviewChange.
  ///
  /// In en, this message translates to:
  /// **'Review change'**
  String get reviewChange;

  /// No description provided for @enterKeyName.
  ///
  /// In en, this message translates to:
  /// **'Write the name of the key.'**
  String get enterKeyName;

  /// No description provided for @enterValue.
  ///
  /// In en, this message translates to:
  /// **'Write the new value.'**
  String get enterValue;

  /// No description provided for @brokenText.
  ///
  /// In en, this message translates to:
  /// **'This text has a broken character. Write it again.'**
  String get brokenText;

  /// No description provided for @enterReason.
  ///
  /// In en, this message translates to:
  /// **'Write a reason of 10 to 500 characters.'**
  String get enterReason;

  /// No description provided for @valueTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Value too large'**
  String get valueTooLarge;

  /// No description provided for @jsonNotValid.
  ///
  /// In en, this message translates to:
  /// **'The JSON is not valid: line {line}, column {column}.'**
  String jsonNotValid(int line, int column);

  /// No description provided for @jsonNotObject.
  ///
  /// In en, this message translates to:
  /// **'The JSON must be an object.'**
  String get jsonNotObject;

  /// No description provided for @cannotEncrypt.
  ///
  /// In en, this message translates to:
  /// **'This browser cannot encrypt the value. Nothing was sent.'**
  String get cannotEncrypt;

  /// No description provided for @reviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Change this secret?'**
  String get reviewTitle;

  /// No description provided for @reviewSecret.
  ///
  /// In en, this message translates to:
  /// **'Secret'**
  String get reviewSecret;

  /// No description provided for @reviewWay.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get reviewWay;

  /// No description provided for @oneKeyOf.
  ///
  /// In en, this message translates to:
  /// **'One key: {name}'**
  String oneKeyOf(String name);

  /// No description provided for @noSecondApproval.
  ///
  /// In en, this message translates to:
  /// **'There is no second approval.'**
  String get noSecondApproval;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @changeSecret.
  ///
  /// In en, this message translates to:
  /// **'Change secret'**
  String get changeSecret;

  /// No description provided for @sending.
  ///
  /// In en, this message translates to:
  /// **'Sending'**
  String get sending;

  /// No description provided for @leaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave without changing the secret?'**
  String get leaveTitle;

  /// No description provided for @stay.
  ///
  /// In en, this message translates to:
  /// **'Stay'**
  String get stay;

  /// No description provided for @leave.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get leave;

  /// No description provided for @resultTitle.
  ///
  /// In en, this message translates to:
  /// **'Result'**
  String get resultTitle;

  /// No description provided for @secretChanged.
  ///
  /// In en, this message translates to:
  /// **'Secret changed'**
  String get secretChanged;

  /// No description provided for @secretNotChanged.
  ///
  /// In en, this message translates to:
  /// **'The secret did not change.'**
  String get secretNotChanged;

  /// No description provided for @resultUnknown.
  ///
  /// In en, this message translates to:
  /// **'We could not confirm whether the secret changed. Check it before you try again.'**
  String get resultUnknown;

  /// No description provided for @useNewValue.
  ///
  /// In en, this message translates to:
  /// **'Applications use the new value when they read the secret again.'**
  String get useNewValue;

  /// No description provided for @noticeNotSent.
  ///
  /// In en, this message translates to:
  /// **'The email for this attempt was not sent'**
  String get noticeNotSent;

  /// No description provided for @viewInHistory.
  ///
  /// In en, this message translates to:
  /// **'View in history'**
  String get viewInHistory;

  /// No description provided for @backToSecrets.
  ///
  /// In en, this message translates to:
  /// **'Back to secrets'**
  String get backToSecrets;

  /// No description provided for @causeNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Your user cannot change secrets.'**
  String get causeNotAllowed;

  /// No description provided for @causeBadRequest.
  ///
  /// In en, this message translates to:
  /// **'The request was not accepted.'**
  String get causeBadRequest;

  /// No description provided for @causeAltered.
  ///
  /// In en, this message translates to:
  /// **'The request arrived altered.'**
  String get causeAltered;

  /// No description provided for @causeKeyChanged.
  ///
  /// In en, this message translates to:
  /// **'The encryption key of the portal changed. Open the secret again.'**
  String get causeKeyChanged;

  /// No description provided for @causeNotChangeable.
  ///
  /// In en, this message translates to:
  /// **'This secret cannot be changed here.'**
  String get causeNotChangeable;

  /// No description provided for @causeChangedMeanwhile.
  ///
  /// In en, this message translates to:
  /// **'This secret changed after you opened it. Open it again.'**
  String get causeChangedMeanwhile;

  /// No description provided for @causeKeyNotFound.
  ///
  /// In en, this message translates to:
  /// **'That key does not exist in this secret. Nothing changed.'**
  String get causeKeyNotFound;

  /// No description provided for @causeKeyNotText.
  ///
  /// In en, this message translates to:
  /// **'The value of that key is not text.'**
  String get causeKeyNotText;

  /// No description provided for @causeNotJsonObject.
  ///
  /// In en, this message translates to:
  /// **'The secret is not a JSON object.'**
  String get causeNotJsonObject;

  /// No description provided for @causeInvalidJson.
  ///
  /// In en, this message translates to:
  /// **'The JSON is not valid.'**
  String get causeInvalidJson;

  /// No description provided for @causeEmptyValue.
  ///
  /// In en, this message translates to:
  /// **'The new value is empty.'**
  String get causeEmptyValue;

  /// No description provided for @causeRepeatedId.
  ///
  /// In en, this message translates to:
  /// **'This request was already used. Open the secret again.'**
  String get causeRepeatedId;

  /// No description provided for @causeEncryptionKeyDenied.
  ///
  /// In en, this message translates to:
  /// **'The encryption key of this secret does not allow the portal.'**
  String get causeEncryptionKeyDenied;

  /// No description provided for @causeAwsError.
  ///
  /// In en, this message translates to:
  /// **'AWS did not accept the change.'**
  String get causeAwsError;

  /// No description provided for @causeNoTime.
  ///
  /// In en, this message translates to:
  /// **'There was not enough time to write it.'**
  String get causeNoTime;

  /// No description provided for @causeNotRecorded.
  ///
  /// In en, this message translates to:
  /// **'The attempt could not be recorded, so nothing changed.'**
  String get causeNotRecorded;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
