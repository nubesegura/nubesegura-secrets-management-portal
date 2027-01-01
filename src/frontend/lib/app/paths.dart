import '../session/return_address.dart';

export '../session/return_address.dart' show historyPath, secretsPath;

/// The form of a new value: the same address whatever secret it holds.
const String changePath = '$secretsPath/change';

/// The open record: which one stays out of the address.
const String recordPath = '$historyPath/record';
