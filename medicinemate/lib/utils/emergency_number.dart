String? validateEmergencyNumber(String? value) {
  final number = value?.trim() ?? '';
  if (number.length < 3 || number.length > 15) {
    return 'Enter 3 to 15 characters.';
  }
  if (!RegExp(r'^\+?\d+$').hasMatch(number)) {
    return 'Use digits and an optional + at the beginning.';
  }
  return null;
}

String? validateOptionalEmergencyContact(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  return validateEmergencyNumber(value);
}
