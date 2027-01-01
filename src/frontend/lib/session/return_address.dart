const String secretsPath = '/secrets';
const String historyPath = '/history';
const String signedOutPath = '/signed-out';
const String loginFailedPath = '/login-failed';

/// The screen to open after the login, taken from the fragment of an address.
///
/// Only the destinations of the menu are kept, so nothing about a secret or a
/// filter of the history is.
String safeReturnPath(String fragment) =>
    fragment == historyPath ||
        fragment.startsWith('$historyPath?') ||
        fragment.startsWith('$historyPath/')
    ? historyPath
    : secretsPath;
