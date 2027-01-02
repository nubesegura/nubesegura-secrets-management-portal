const String secretsPath = '/secrets';
const String renewalsPath = '/renewals';
const String historyPath = '/history';
const String signedOutPath = '/signed-out';
const String loginFailedPath = '/login-failed';

/// The screen to open after the login, taken from the fragment of an address.
///
/// Only the destinations of the menu are kept, so nothing about a secret or a
/// filter of the history is.
String safeReturnPath(String fragment) {
  for (final String kept in <String>[renewalsPath, historyPath]) {
    if (fragment == kept ||
        fragment.startsWith('$kept?') ||
        fragment.startsWith('$kept/')) {
      return kept;
    }
  }
  return secretsPath;
}
