import '../session/return_address.dart';

export '../session/return_address.dart' show historyPath, secretsPath;

/// The form of a new value: the same address whatever secret it holds.
const String changePath = '$secretsPath/change';
