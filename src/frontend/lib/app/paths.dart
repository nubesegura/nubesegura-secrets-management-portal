import '../session/return_address.dart';

export '../session/return_address.dart'
    show historyPath, renewalsPath, secretsPath;

/// The form of a new value: the same address whatever secret it holds.
const String changePath = '$secretsPath/change';

/// The open record: which one stays out of the address.
const String recordPath = '$historyPath/record';

/// The open entry and its forms: no address names a secret or a filter.
const String renewalEntryPath = '$renewalsPath/entry';
const String renewalRegisterPath = '$renewalsPath/register';
const String renewalEditPath = '$renewalsPath/edit';

/// The form of a new value, reached from an entry.
const String renewalChangePath = '$renewalsPath/change';
