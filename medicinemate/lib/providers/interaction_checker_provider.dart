import 'package:flutter/foundation.dart';

import '../services/interaction_check_service.dart';

class InteractionCheckerProvider extends ChangeNotifier {
  final InteractionCheckService service;
  bool isLoading = false;
  InteractionCheckResult? result;
  String? error;

  InteractionCheckerProvider({required this.service});

  Future<void> check(List<String> medicineNames) async {
    if (isLoading) return;
    if (medicineNames.length < 2) {
      error = 'Select at least two medicines.';
      result = null;
      notifyListeners();
      return;
    }
    isLoading = true;
    error = null;
    notifyListeners();
    try {
      result = await service.check(medicineNames);
    } catch (_) {
      error = 'The interaction lookup failed. Please try again.';
      result = null;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }
}
