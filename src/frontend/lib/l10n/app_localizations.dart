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

  /// No description provided for @noAccounts.
  ///
  /// In en, this message translates to:
  /// **'No account is connected to the portal yet.'**
  String get noAccounts;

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
  /// **'Last change (UTC)'**
  String get columnLastChange;

  /// No description provided for @lastChangeUtc.
  ///
  /// In en, this message translates to:
  /// **'Last change (UTC) {date}'**
  String lastChangeUtc(String date);

  /// No description provided for @lastChange.
  ///
  /// In en, this message translates to:
  /// **'Last change {date}'**
  String lastChange(String date);

  /// No description provided for @ageMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{just now} =1{1 minute ago} other{{count} minutes ago}}'**
  String ageMinutes(int count);

  /// No description provided for @ageHours.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 hour ago} other{{count} hours ago}}'**
  String ageHours(int count);

  /// No description provided for @ageDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day ago} other{{count} days ago}}'**
  String ageDays(int count);

  /// No description provided for @ageMonths.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 month ago} other{{count} months ago}}'**
  String ageMonths(int count);

  /// No description provided for @ageYears.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 year ago} other{{count} years ago}}'**
  String ageYears(int count);

  /// No description provided for @dateAge.
  ///
  /// In en, this message translates to:
  /// **'{date} · {age}'**
  String dateAge(String date, String age);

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

  /// No description provided for @filters.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get filters;

  /// No description provided for @filtersActive.
  ///
  /// In en, this message translates to:
  /// **'Filters ({count})'**
  String filtersActive(int count);

  /// No description provided for @dates.
  ///
  /// In en, this message translates to:
  /// **'Dates'**
  String get dates;

  /// No description provided for @dateRange.
  ///
  /// In en, this message translates to:
  /// **'{from} to {to}'**
  String dateRange(String from, String to);

  /// No description provided for @allValues.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get allValues;

  /// No description provided for @secretFilter.
  ///
  /// In en, this message translates to:
  /// **'Secret'**
  String get secretFilter;

  /// No description provided for @personFilter.
  ///
  /// In en, this message translates to:
  /// **'Person'**
  String get personFilter;

  /// No description provided for @resultFilter.
  ///
  /// In en, this message translates to:
  /// **'Result'**
  String get resultFilter;

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// No description provided for @resultChangedWord.
  ///
  /// In en, this message translates to:
  /// **'Changed'**
  String get resultChangedWord;

  /// No description provided for @resultFailedWord.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get resultFailedWord;

  /// No description provided for @resultRejectedWord.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get resultRejectedWord;

  /// No description provided for @resultUnknownWord.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get resultUnknownWord;

  /// No description provided for @columnWhen.
  ///
  /// In en, this message translates to:
  /// **'When'**
  String get columnWhen;

  /// No description provided for @loadOlder.
  ///
  /// In en, this message translates to:
  /// **'Load older records'**
  String get loadOlder;

  /// No description provided for @searchedBack.
  ///
  /// In en, this message translates to:
  /// **'Searched back to {date}. There may be older records.'**
  String searchedBack(String date);

  /// No description provided for @historyEmpty.
  ///
  /// In en, this message translates to:
  /// **'There are no changes yet'**
  String get historyEmpty;

  /// No description provided for @historyNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No records match. Clear the filters.'**
  String get historyNoMatches;

  /// No description provided for @historyNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'The history cannot be read now.'**
  String get historyNotAvailable;

  /// No description provided for @recordTitle.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get recordTitle;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @recordPerson.
  ///
  /// In en, this message translates to:
  /// **'Person'**
  String get recordPerson;

  /// No description provided for @recordNumber.
  ///
  /// In en, this message translates to:
  /// **'Record number'**
  String get recordNumber;

  /// No description provided for @notRead.
  ///
  /// In en, this message translates to:
  /// **'Not read'**
  String get notRead;

  /// No description provided for @noticeSent.
  ///
  /// In en, this message translates to:
  /// **'Notice sent'**
  String get noticeSent;

  /// No description provided for @noticeNotConfirmed.
  ///
  /// In en, this message translates to:
  /// **'The email notice is not confirmed'**
  String get noticeNotConfirmed;

  /// No description provided for @recordNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'The user could not change secrets.'**
  String get recordNotAllowed;

  /// No description provided for @recordAccessNotVerified.
  ///
  /// In en, this message translates to:
  /// **'The access of the user could not be verified.'**
  String get recordAccessNotVerified;

  /// No description provided for @recordKeyChanged.
  ///
  /// In en, this message translates to:
  /// **'The encryption key of the portal had changed.'**
  String get recordKeyChanged;

  /// No description provided for @recordChangedMeanwhile.
  ///
  /// In en, this message translates to:
  /// **'The secret changed after the person opened it.'**
  String get recordChangedMeanwhile;

  /// No description provided for @recordRepeatedId.
  ///
  /// In en, this message translates to:
  /// **'The request had already been used.'**
  String get recordRepeatedId;

  /// No description provided for @causeNotConfirmed.
  ///
  /// In en, this message translates to:
  /// **'The write could not be confirmed.'**
  String get causeNotConfirmed;

  /// No description provided for @causeInProgress.
  ///
  /// In en, this message translates to:
  /// **'The attempt was still running.'**
  String get causeInProgress;

  /// No description provided for @causeResultNotRecorded.
  ///
  /// In en, this message translates to:
  /// **'The result could not be recorded.'**
  String get causeResultNotRecorded;

  /// No description provided for @causeOther.
  ///
  /// In en, this message translates to:
  /// **'Other cause: {code}'**
  String causeOther(String code);

  /// No description provided for @recordKeyNotFound.
  ///
  /// In en, this message translates to:
  /// **'That key does not exist in this secret.'**
  String get recordKeyNotFound;

  /// No description provided for @changeMayBeApplied.
  ///
  /// In en, this message translates to:
  /// **'The last change may or may not have been applied. Check the history before you try again.'**
  String get changeMayBeApplied;

  /// No description provided for @navRenewals.
  ///
  /// In en, this message translates to:
  /// **'Renewals'**
  String get navRenewals;

  /// No description provided for @registerSecret.
  ///
  /// In en, this message translates to:
  /// **'Register secret'**
  String get registerSecret;

  /// No description provided for @registerTitle.
  ///
  /// In en, this message translates to:
  /// **'Register a secret'**
  String get registerTitle;

  /// No description provided for @entryTitle.
  ///
  /// In en, this message translates to:
  /// **'Entry'**
  String get entryTitle;

  /// No description provided for @editTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit entry'**
  String get editTitle;

  /// No description provided for @filterAll.
  ///
  /// In en, this message translates to:
  /// **'All ({count})'**
  String filterAll(int count);

  /// No description provided for @filterMonth.
  ///
  /// In en, this message translates to:
  /// **'1 month or less ({count})'**
  String filterMonth(int count);

  /// No description provided for @filterFortnight.
  ///
  /// In en, this message translates to:
  /// **'15 days or less ({count})'**
  String filterFortnight(int count);

  /// No description provided for @entriesShown.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry shown} other{{count} entries shown}}'**
  String entriesShown(int count);

  /// No description provided for @renewalsHelp.
  ///
  /// In en, this message translates to:
  /// **'Overdue secrets always appear. 1 month is 30 days. Days are in UTC.'**
  String get renewalsHelp;

  /// No description provided for @overdueBy.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Overdue by 1 day} other{Overdue by {count} days}}'**
  String overdueBy(int count);

  /// No description provided for @dueToday.
  ///
  /// In en, this message translates to:
  /// **'Due today'**
  String get dueToday;

  /// No description provided for @daysLeft.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day left} other{{count} days left}}'**
  String daysLeft(int count);

  /// No description provided for @noRegistered.
  ///
  /// In en, this message translates to:
  /// **'No secret is registered yet.'**
  String get noRegistered;

  /// No description provided for @nothingDue.
  ///
  /// In en, this message translates to:
  /// **'Nothing is due in this time.'**
  String get nothingDue;

  /// No description provided for @renewalsNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'The register is not available now.'**
  String get renewalsNotAvailable;

  /// No description provided for @registerNotComplete.
  ///
  /// In en, this message translates to:
  /// **'Not all the entries are shown.'**
  String get registerNotComplete;

  /// No description provided for @auditorNoState.
  ///
  /// In en, this message translates to:
  /// **'The state of the secrets in their accounts is not checked in this view.'**
  String get auditorNoState;

  /// No description provided for @markGone.
  ///
  /// In en, this message translates to:
  /// **'Not in the portal any more'**
  String get markGone;

  /// No description provided for @markRotates.
  ///
  /// In en, this message translates to:
  /// **'Rotates automatically'**
  String get markRotates;

  /// No description provided for @markManaged.
  ///
  /// In en, this message translates to:
  /// **'Managed by another AWS service'**
  String get markManaged;

  /// No description provided for @markReplica.
  ///
  /// In en, this message translates to:
  /// **'Copy of another Region'**
  String get markReplica;

  /// No description provided for @markNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Account not connected'**
  String get markNotConnected;

  /// No description provided for @markUnchecked.
  ///
  /// In en, this message translates to:
  /// **'Could not be checked'**
  String get markUnchecked;

  /// No description provided for @columnEvery.
  ///
  /// In en, this message translates to:
  /// **'Every'**
  String get columnEvery;

  /// No description provided for @nextDate.
  ///
  /// In en, this message translates to:
  /// **'Next date'**
  String get nextDate;

  /// No description provided for @everyDays.
  ///
  /// In en, this message translates to:
  /// **'Every {count} days'**
  String everyDays(int count);

  /// No description provided for @periodDays.
  ///
  /// In en, this message translates to:
  /// **'{count} days'**
  String periodDays(int count);

  /// No description provided for @renewEvery.
  ///
  /// In en, this message translates to:
  /// **'Renew every (days)'**
  String get renewEvery;

  /// No description provided for @startDay.
  ///
  /// In en, this message translates to:
  /// **'Counted from'**
  String get startDay;

  /// No description provided for @editedBy.
  ///
  /// In en, this message translates to:
  /// **'Edited by {name}'**
  String editedBy(String name);

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @remove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get remove;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @saving.
  ///
  /// In en, this message translates to:
  /// **'Saving'**
  String get saving;

  /// No description provided for @renewalSaved.
  ///
  /// In en, this message translates to:
  /// **'Renewal saved'**
  String get renewalSaved;

  /// No description provided for @entryRemoved.
  ///
  /// In en, this message translates to:
  /// **'Entry removed'**
  String get entryRemoved;

  /// No description provided for @removeQuestion.
  ///
  /// In en, this message translates to:
  /// **'Remove this entry? The reminders stop. The secret is not changed.'**
  String get removeQuestion;

  /// No description provided for @editReasonHelp.
  ///
  /// In en, this message translates to:
  /// **'Visible in the history. Do not write a value here.'**
  String get editReasonHelp;

  /// No description provided for @secretLabel.
  ///
  /// In en, this message translates to:
  /// **'Secret'**
  String get secretLabel;

  /// No description provided for @chooseSecret.
  ///
  /// In en, this message translates to:
  /// **'Choose a secret.'**
  String get chooseSecret;

  /// No description provided for @alreadyRegisteredOption.
  ///
  /// In en, this message translates to:
  /// **'Already registered'**
  String get alreadyRegisteredOption;

  /// No description provided for @secretOption.
  ///
  /// In en, this message translates to:
  /// **'{name} - {why}'**
  String secretOption(String name, String why);

  /// No description provided for @noSecretLeft.
  ///
  /// In en, this message translates to:
  /// **'No secret is left to register in this account.'**
  String get noSecretLeft;

  /// No description provided for @dateHelp.
  ///
  /// In en, this message translates to:
  /// **'Calculated from today. You can change it.'**
  String get dateHelp;

  /// No description provided for @editDateHelp.
  ///
  /// In en, this message translates to:
  /// **'As 2 Apr 2027 or 2027-04-02.'**
  String get editDateHelp;

  /// No description provided for @pickDate.
  ///
  /// In en, this message translates to:
  /// **'Pick a date'**
  String get pickDate;

  /// No description provided for @dateOutOfRange.
  ///
  /// In en, this message translates to:
  /// **'Choose a day from today to 730 days ahead.'**
  String get dateOutOfRange;

  /// No description provided for @dateNotRead.
  ///
  /// In en, this message translates to:
  /// **'Write the date as 2 Apr 2027 or 2027-04-02.'**
  String get dateNotRead;

  /// No description provided for @nothingSaved.
  ///
  /// In en, this message translates to:
  /// **'Nothing was saved.'**
  String get nothingSaved;

  /// No description provided for @nothingSavedBecause.
  ///
  /// In en, this message translates to:
  /// **'Nothing was saved. {cause}'**
  String nothingSavedBecause(String cause);

  /// No description provided for @alreadyRegistered.
  ///
  /// In en, this message translates to:
  /// **'This secret is already registered.'**
  String get alreadyRegistered;

  /// No description provided for @changedMeanwhile.
  ///
  /// In en, this message translates to:
  /// **'This entry changed after you opened it. Nothing was saved. Check it and try again.'**
  String get changedMeanwhile;

  /// No description provided for @editNotConfirmed.
  ///
  /// In en, this message translates to:
  /// **'It could not be confirmed. Check the entry before you try again.'**
  String get editNotConfirmed;

  /// No description provided for @causeEditNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Your user cannot edit the register.'**
  String get causeEditNotAllowed;

  /// No description provided for @causeEditNotRecorded.
  ///
  /// In en, this message translates to:
  /// **'The edit could not be recorded.'**
  String get causeEditNotRecorded;

  /// No description provided for @leaveFormTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave without saving?'**
  String get leaveFormTitle;

  /// No description provided for @editMayBeSaved.
  ///
  /// In en, this message translates to:
  /// **'The last edit may or may not have been saved. Check Renewals before you try again.'**
  String get editMayBeSaved;

  /// No description provided for @typeFilter.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get typeFilter;

  /// No description provided for @typeChanges.
  ///
  /// In en, this message translates to:
  /// **'Secret changes'**
  String get typeChanges;

  /// No description provided for @typeRenewals.
  ///
  /// In en, this message translates to:
  /// **'Renewals'**
  String get typeRenewals;

  /// No description provided for @renewalRegistered.
  ///
  /// In en, this message translates to:
  /// **'Renewal registered'**
  String get renewalRegistered;

  /// No description provided for @renewalEdited.
  ///
  /// In en, this message translates to:
  /// **'Renewal edited'**
  String get renewalEdited;

  /// No description provided for @renewalRenewed.
  ///
  /// In en, this message translates to:
  /// **'Marked as renewed'**
  String get renewalRenewed;

  /// No description provided for @renewalRemoved.
  ///
  /// In en, this message translates to:
  /// **'Renewal removed'**
  String get renewalRemoved;

  /// No description provided for @renewalOther.
  ///
  /// In en, this message translates to:
  /// **'Renewal'**
  String get renewalOther;

  /// No description provided for @recordPeriod.
  ///
  /// In en, this message translates to:
  /// **'Period'**
  String get recordPeriod;

  /// No description provided for @alreadyRenewed.
  ///
  /// In en, this message translates to:
  /// **'Already renewed'**
  String get alreadyRenewed;

  /// No description provided for @alreadyRenewedTitle.
  ///
  /// In en, this message translates to:
  /// **'Already renewed?'**
  String get alreadyRenewedTitle;

  /// No description provided for @renewedOn.
  ///
  /// In en, this message translates to:
  /// **'Renewed on'**
  String get renewedOn;

  /// No description provided for @renewedOnOutOfRange.
  ///
  /// In en, this message translates to:
  /// **'Choose a day from {start} to today.'**
  String renewedOnOutOfRange(String start);

  /// No description provided for @resultingDate.
  ///
  /// In en, this message translates to:
  /// **'Next date: {date}'**
  String resultingDate(String date);

  /// No description provided for @backToRenewal.
  ///
  /// In en, this message translates to:
  /// **'Back to the renewal'**
  String get backToRenewal;

  /// No description provided for @nextRenewal.
  ///
  /// In en, this message translates to:
  /// **'Next renewal: {date}'**
  String nextRenewal(String date);

  /// No description provided for @nextRenewalKept.
  ///
  /// In en, this message translates to:
  /// **'Next renewal: {date}. A newer renewal is already registered, so the date did not move.'**
  String nextRenewalKept(String date);

  /// No description provided for @nextRenewalField.
  ///
  /// In en, this message translates to:
  /// **'Next renewal'**
  String get nextRenewalField;

  /// No description provided for @renewalNotUpdated.
  ///
  /// In en, this message translates to:
  /// **'The secret changed, but its renewal date may not have been updated. Check its entry in Renewals. Only if the date did not move, use Already renewed with the day of this change.'**
  String get renewalNotUpdated;

  /// No description provided for @renewalNotChecked.
  ///
  /// In en, this message translates to:
  /// **'The secret changed. If it is in Renewals, check its date. Only if the date did not move, use Already renewed with the day of this change.'**
  String get renewalNotChecked;

  /// No description provided for @unknownRenew.
  ///
  /// In en, this message translates to:
  /// **'If it is in Renewals and it did change, use Already renewed with the day of that change.'**
  String get unknownRenew;

  /// No description provided for @renewedOnHelp.
  ///
  /// In en, this message translates to:
  /// **'The day when the secret was changed, which may not be today. As 2 Apr 2027 or 2027-04-02.'**
  String get renewedOnHelp;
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
