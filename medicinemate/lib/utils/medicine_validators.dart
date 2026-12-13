String? validateMedicineName(String? value) {
  final name = value?.trim() ?? '';
  if (name.isEmpty) return 'Enter a medicine name.';
  if (name.length < 2) {
    return 'Medicine name must be at least 2 characters.';
  }
  return null;
}

String? validateMedicineDosage(String? value) {
  if (value == null || value.trim().isEmpty) {
    return 'Enter a dosage.';
  }
  return null;
}

String? validateMedicineStock(String? value) {
  if (value == null || value.trim().isEmpty) {
    return 'Enter a stock count.';
  }
  final stock = int.tryParse(value.trim());
  if (stock == null || stock < 0 || stock > 10000) {
    return 'Enter a whole number from 0 to 10000.';
  }
  return null;
}

String? validateMedicineFrequency(String? value) {
  return value == null ? 'Choose a frequency.' : null;
}
