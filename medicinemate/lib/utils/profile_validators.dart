String? validateProfileName(String? value) {
  final name = value?.trim() ?? '';
  if (name.isEmpty) return 'Enter your name.';
  if (name.length < 2) return 'Name must be at least 2 characters.';
  return null;
}

String? validateProfilePhone(String? value) {
  final phone = value?.trim() ?? '';
  if (!RegExp(r'^\d{10,13}$').hasMatch(phone)) {
    return 'Enter a phone number with 10 to 13 digits.';
  }
  return null;
}
