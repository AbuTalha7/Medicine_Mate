import 'dart:async';

String loadingErrorMessage(Object? error, {required String itemName}) {
  final normalized = error.toString().toLowerCase();
  if (normalized.contains('permission-denied') ||
      normalized.contains('permission denied')) {
    return 'Please sign in again.';
  }
  if (normalized.contains('unavailable') ||
      normalized.contains('network') ||
      normalized.contains('socketexception') ||
      normalized.contains('connection')) {
    return "Couldn't load your $itemName. Check your internet connection and try again.";
  }
  return "Couldn't load your $itemName. Check your internet connection and try again.";
}

String savingErrorMessage(Object error, {required String itemName}) {
  if (error is TimeoutException) {
    return 'Saving is taking too long. Check your connection.';
  }

  final normalized = error.toString().toLowerCase();
  if (normalized.contains('permission-denied') ||
      normalized.contains('permission denied')) {
    return 'Please sign in again.';
  }
  if (normalized.contains('unavailable') ||
      normalized.contains('network') ||
      normalized.contains('socketexception') ||
      normalized.contains('connection')) {
    return 'No internet connection. Check your connection and try again.';
  }
  return "Couldn't save your $itemName. Please try again.";
}
