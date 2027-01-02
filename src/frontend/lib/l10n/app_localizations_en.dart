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
  String get navSecrets => 'Secrets';

  @override
  String get navHistory => 'History';

  @override
  String get account => 'Account';

  @override
  String get signOut => 'Sign out';

  @override
  String get signIn => 'Sign in';

  @override
  String get loading => 'Loading';

  @override
  String get closedMessage => 'The portal is not open yet.';

  @override
  String get signedOutMessage => 'You are signed out.';

  @override
  String get sessionEndedMessage => 'Your session ended. Sign in to continue.';

  @override
  String get loginFailedMessage => 'Login failed. Try again.';

  @override
  String get noGroupMessage =>
      'Your user has no access to this portal. Contact SecOps.';

  @override
  String get accessNotVerifiedMessage => 'Your access could not be verified.';

  @override
  String get tooManyRequests => 'Too many requests. Try again in a moment.';

  @override
  String get unexpectedError => 'Something went wrong.';

  @override
  String unexpectedErrorReference(String reference) {
    return 'Something went wrong. Reference: $reference';
  }

  @override
  String get tryAgain => 'Try again';

  @override
  String get practiceStrip => 'Practice secrets. No real account is connected.';

  @override
  String get development => 'Development';

  @override
  String get production => 'Production';

  @override
  String get practice => 'Practice';

  @override
  String get accountLabel => 'Account';

  @override
  String get chooseAccount => 'Choose an account';

  @override
  String get noAccounts => 'No account is connected to the portal yet.';

  @override
  String get searchByName => 'Search by name';

  @override
  String get columnName => 'Name';

  @override
  String get columnDescription => 'Description';

  @override
  String get columnLastChange => 'Last change (UTC)';

  @override
  String lastChangeUtc(String date) {
    return 'Last change (UTC) $date';
  }

  @override
  String lastChange(String date) {
    return 'Last change $date';
  }

  @override
  String ageMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes ago',
      one: '1 minute ago',
      zero: 'just now',
    );
    return '$_temp0';
  }

  @override
  String ageHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours ago',
      one: '1 hour ago',
    );
    return '$_temp0';
  }

  @override
  String ageDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String ageMonths(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count months ago',
      one: '1 month ago',
    );
    return '$_temp0';
  }

  @override
  String ageYears(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count years ago',
      one: '1 year ago',
    );
    return '$_temp0';
  }

  @override
  String dateAge(String date, String age) {
    return '$date · $age';
  }

  @override
  String get noSecrets =>
      'This account has no enabled secrets. The team that owns a secret enables it with a tag.';

  @override
  String get noMatches => 'No secrets match your search.';

  @override
  String get partialList =>
      'The list is partial. Not all the secrets of this account are shown.';

  @override
  String get accountNotAvailable => 'This account is not available now.';

  @override
  String get whyRotates => 'Rotates automatically: not changeable here';

  @override
  String get whyManaged =>
      'Managed by another AWS service: not changeable here';

  @override
  String get whyReplica => 'Copy of another Region: not changeable here';

  @override
  String get secretNotAvailable =>
      'This secret is not available in the portal.';

  @override
  String get currentValueHidden => 'The current value is never shown.';

  @override
  String get whatToChange => 'What do you want to change?';

  @override
  String get wayText => 'Plain text';

  @override
  String get wayJson => 'Whole JSON';

  @override
  String get wayKey => 'One key';

  @override
  String get keyName => 'Key name';

  @override
  String get newValue => 'New value';

  @override
  String get reason => 'Reason';

  @override
  String get reasonHelp =>
      'Visible in the history. Do not write the value here.';

  @override
  String get showValue => 'Show what I write';

  @override
  String get hideValue => 'Hide what I write';

  @override
  String get cancel => 'Cancel';

  @override
  String get reviewChange => 'Review change';

  @override
  String get enterKeyName => 'Write the name of the key.';

  @override
  String get enterValue => 'Write the new value.';

  @override
  String get brokenText => 'This text has a broken character. Write it again.';

  @override
  String get enterReason => 'Write a reason of 10 to 500 characters.';

  @override
  String get valueTooLarge => 'Value too large';

  @override
  String jsonNotValid(int line, int column) {
    return 'The JSON is not valid: line $line, column $column.';
  }

  @override
  String get jsonNotObject => 'The JSON must be an object.';

  @override
  String get cannotEncrypt =>
      'This browser cannot encrypt the value. Nothing was sent.';

  @override
  String get reviewTitle => 'Change this secret?';

  @override
  String get reviewSecret => 'Secret';

  @override
  String get reviewWay => 'Change';

  @override
  String oneKeyOf(String name) {
    return 'One key: $name';
  }

  @override
  String get noSecondApproval => 'There is no second approval.';

  @override
  String get back => 'Back';

  @override
  String get changeSecret => 'Change secret';

  @override
  String get sending => 'Sending';

  @override
  String get leaveTitle => 'Leave without changing the secret?';

  @override
  String get stay => 'Stay';

  @override
  String get leave => 'Leave';

  @override
  String get resultTitle => 'Result';

  @override
  String get secretChanged => 'Secret changed';

  @override
  String get secretNotChanged => 'The secret did not change.';

  @override
  String get resultUnknown =>
      'We could not confirm whether the secret changed. Check it before you try again.';

  @override
  String get useNewValue =>
      'Applications use the new value when they read the secret again.';

  @override
  String get noticeNotSent => 'The email for this attempt was not sent';

  @override
  String get viewInHistory => 'View in history';

  @override
  String get backToSecrets => 'Back to secrets';

  @override
  String get causeNotAllowed => 'Your user cannot change secrets.';

  @override
  String get causeBadRequest => 'The request was not accepted.';

  @override
  String get causeAltered => 'The request arrived altered.';

  @override
  String get causeKeyChanged =>
      'The encryption key of the portal changed. Open the secret again.';

  @override
  String get causeNotChangeable => 'This secret cannot be changed here.';

  @override
  String get causeChangedMeanwhile =>
      'This secret changed after you opened it. Open it again.';

  @override
  String get causeKeyNotFound =>
      'That key does not exist in this secret. Nothing changed.';

  @override
  String get causeKeyNotText => 'The value of that key is not text.';

  @override
  String get causeNotJsonObject => 'The secret is not a JSON object.';

  @override
  String get causeInvalidJson => 'The JSON is not valid.';

  @override
  String get causeEmptyValue => 'The new value is empty.';

  @override
  String get causeRepeatedId =>
      'This request was already used. Open the secret again.';

  @override
  String get causeEncryptionKeyDenied =>
      'The encryption key of this secret does not allow the portal.';

  @override
  String get causeAwsError => 'AWS did not accept the change.';

  @override
  String get causeNoTime => 'There was not enough time to write it.';

  @override
  String get causeNotRecorded =>
      'The attempt could not be recorded, so nothing changed.';

  @override
  String get filters => 'Filters';

  @override
  String filtersActive(int count) {
    return 'Filters ($count)';
  }

  @override
  String get dates => 'Dates';

  @override
  String dateRange(String from, String to) {
    return '$from to $to';
  }

  @override
  String get allValues => 'All';

  @override
  String get secretFilter => 'Secret';

  @override
  String get personFilter => 'Person';

  @override
  String get resultFilter => 'Result';

  @override
  String get clear => 'Clear';

  @override
  String get done => 'Done';

  @override
  String get resultChangedWord => 'Changed';

  @override
  String get resultFailedWord => 'Failed';

  @override
  String get resultRejectedWord => 'Rejected';

  @override
  String get resultUnknownWord => 'Unknown';

  @override
  String get columnWhen => 'When';

  @override
  String get loadOlder => 'Load older records';

  @override
  String searchedBack(String date) {
    return 'Searched back to $date. There may be older records.';
  }

  @override
  String get historyEmpty => 'There are no changes yet';

  @override
  String get historyNoMatches => 'No records match. Clear the filters.';

  @override
  String get historyNotAvailable => 'The history cannot be read now.';

  @override
  String get recordTitle => 'Record';

  @override
  String get close => 'Close';

  @override
  String get recordPerson => 'Person';

  @override
  String get recordNumber => 'Record number';

  @override
  String get notRead => 'Not read';

  @override
  String get noticeSent => 'Notice sent';

  @override
  String get noticeNotConfirmed => 'The email notice is not confirmed';

  @override
  String get recordNotAllowed => 'The user could not change secrets.';

  @override
  String get recordAccessNotVerified =>
      'The access of the user could not be verified.';

  @override
  String get recordKeyChanged =>
      'The encryption key of the portal had changed.';

  @override
  String get recordChangedMeanwhile =>
      'The secret changed after the person opened it.';

  @override
  String get recordRepeatedId => 'The request had already been used.';

  @override
  String get causeNotConfirmed => 'The write could not be confirmed.';

  @override
  String get causeInProgress => 'The attempt was still running.';

  @override
  String get causeResultNotRecorded => 'The result could not be recorded.';

  @override
  String causeOther(String code) {
    return 'Other cause: $code';
  }

  @override
  String get recordKeyNotFound => 'That key does not exist in this secret.';

  @override
  String get changeMayBeApplied =>
      'The last change may or may not have been applied. Check the history before you try again.';

  @override
  String get navRenewals => 'Renewals';

  @override
  String get registerSecret => 'Register secret';

  @override
  String get registerTitle => 'Register a secret';

  @override
  String get entryTitle => 'Entry';

  @override
  String get editTitle => 'Edit entry';

  @override
  String filterAll(int count) {
    return 'All ($count)';
  }

  @override
  String filterMonth(int count) {
    return '1 month or less ($count)';
  }

  @override
  String filterFortnight(int count) {
    return '15 days or less ($count)';
  }

  @override
  String entriesShown(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries shown',
      one: '1 entry shown',
    );
    return '$_temp0';
  }

  @override
  String get renewalsHelp =>
      'Overdue secrets always appear. 1 month is 30 days. Days are in UTC.';

  @override
  String overdueBy(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Overdue by $count days',
      one: 'Overdue by 1 day',
    );
    return '$_temp0';
  }

  @override
  String get dueToday => 'Due today';

  @override
  String daysLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days left',
      one: '1 day left',
    );
    return '$_temp0';
  }

  @override
  String get noRegistered => 'No secret is registered yet.';

  @override
  String get nothingDue => 'Nothing is due in this time.';

  @override
  String get renewalsNotAvailable => 'The register is not available now.';

  @override
  String get registerNotComplete => 'Not all the entries are shown.';

  @override
  String get auditorNoState =>
      'The state of the secrets in their accounts is not checked in this view.';

  @override
  String get markGone => 'Not in the portal any more';

  @override
  String get markRotates => 'Rotates automatically';

  @override
  String get markManaged => 'Managed by another AWS service';

  @override
  String get markReplica => 'Copy of another Region';

  @override
  String get markNotConnected => 'Account not connected';

  @override
  String get markUnchecked => 'Could not be checked';

  @override
  String get columnEvery => 'Every';

  @override
  String get nextDate => 'Next date';

  @override
  String everyDays(int count) {
    return 'Every $count days';
  }

  @override
  String periodDays(int count) {
    return '$count days';
  }

  @override
  String get renewEvery => 'Renew every (days)';

  @override
  String get startDay => 'Counted from';

  @override
  String editedBy(String name) {
    return 'Edited by $name';
  }

  @override
  String get edit => 'Edit';

  @override
  String get remove => 'Remove';

  @override
  String get save => 'Save';

  @override
  String get saving => 'Saving';

  @override
  String get renewalSaved => 'Renewal saved';

  @override
  String get entryRemoved => 'Entry removed';

  @override
  String get removeQuestion =>
      'Remove this entry? The reminders stop. The secret is not changed.';

  @override
  String get editReasonHelp =>
      'Visible in the history. Do not write a value here.';

  @override
  String get secretLabel => 'Secret';

  @override
  String get chooseSecret => 'Choose a secret.';

  @override
  String get alreadyRegisteredOption => 'Already registered';

  @override
  String secretOption(String name, String why) {
    return '$name - $why';
  }

  @override
  String get noSecretLeft => 'No secret is left to register in this account.';

  @override
  String get dateHelp => 'Calculated from today. You can change it.';

  @override
  String get editDateHelp => 'As 2 Apr 2027 or 2027-04-02.';

  @override
  String get pickDate => 'Pick a date';

  @override
  String get dateOutOfRange => 'Choose a day from today to 730 days ahead.';

  @override
  String get dateNotRead => 'Write the date as 2 Apr 2027 or 2027-04-02.';

  @override
  String get nothingSaved => 'Nothing was saved.';

  @override
  String nothingSavedBecause(String cause) {
    return 'Nothing was saved. $cause';
  }

  @override
  String get alreadyRegistered => 'This secret is already registered.';

  @override
  String get changedMeanwhile =>
      'This entry changed after you opened it. Nothing was saved. Check it and try again.';

  @override
  String get editNotConfirmed =>
      'It could not be confirmed. Check the entry before you try again.';

  @override
  String get causeEditNotAllowed => 'Your user cannot edit the register.';

  @override
  String get causeEditNotRecorded => 'The edit could not be recorded.';

  @override
  String get leaveFormTitle => 'Leave without saving?';

  @override
  String get editMayBeSaved =>
      'The last edit may or may not have been saved. Check Renewals before you try again.';

  @override
  String get typeFilter => 'Type';

  @override
  String get typeChanges => 'Secret changes';

  @override
  String get typeRenewals => 'Renewals';

  @override
  String get renewalRegistered => 'Renewal registered';

  @override
  String get renewalEdited => 'Renewal edited';

  @override
  String get renewalRenewed => 'Marked as renewed';

  @override
  String get renewalRemoved => 'Renewal removed';

  @override
  String get renewalOther => 'Renewal';

  @override
  String get recordPeriod => 'Period';

  @override
  String get alreadyRenewed => 'Already renewed';

  @override
  String get alreadyRenewedTitle => 'Already renewed?';

  @override
  String get renewedOn => 'Renewed on';

  @override
  String renewedOnOutOfRange(String start) {
    return 'Choose a day from $start to today.';
  }

  @override
  String resultingDate(String date) {
    return 'Next date: $date';
  }

  @override
  String get backToRenewal => 'Back to the renewal';

  @override
  String nextRenewal(String date) {
    return 'Next renewal: $date';
  }

  @override
  String nextRenewalKept(String date) {
    return 'Next renewal: $date. A newer renewal is already registered, so the date did not move.';
  }

  @override
  String get nextRenewalField => 'Next renewal';

  @override
  String get renewalNotUpdated =>
      'The secret changed, but its renewal date may not have been updated. Check its entry in Renewals. Only if the date did not move, use Already renewed with the day of this change.';

  @override
  String get renewalNotChecked =>
      'The secret changed. If it is in Renewals, check its date. Only if the date did not move, use Already renewed with the day of this change.';

  @override
  String get unknownRenew =>
      'If it is in Renewals and it did change, use Already renewed with the day of that change.';

  @override
  String get renewedOnHelp =>
      'The day when the secret was changed, which may not be today. As 2 Apr 2027 or 2027-04-02.';
}
