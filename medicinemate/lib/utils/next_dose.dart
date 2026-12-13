import 'package:flutter/material.dart';

import '../models/medicine.dart';

class NextDose {
  final Medicine medicine;
  final TimeOfDay time;
  final bool isTomorrow;

  const NextDose({
    required this.medicine,
    required this.time,
    required this.isTomorrow,
  });
}

TimeOfDay? parseMedicineTime(String value) {
  final match = RegExp(
    r'^(\d{1,2}):(\d{2})(?:\s*(AM|PM))?$',
    caseSensitive: false,
  ).firstMatch(value.trim());
  if (match == null) return null;

  final hour = int.tryParse(match.group(1)!);
  final minute = int.tryParse(match.group(2)!);
  final period = match.group(3)?.toUpperCase();
  if (hour == null || minute == null || minute > 59) return null;

  if (period == null) {
    if (hour > 23) return null;
    return TimeOfDay(hour: hour, minute: minute);
  }

  if (hour < 1 || hour > 12) return null;
  return TimeOfDay(
    hour: (hour % 12) + (period == 'PM' ? 12 : 0),
    minute: minute,
  );
}

NextDose? findNextDose(List<Medicine> medicines, DateTime now) {
  final candidates = <({Medicine medicine, TimeOfDay time})>[];
  for (final medicine in medicines) {
    final time = parseMedicineTime(medicine.time);
    if (time != null) candidates.add((medicine: medicine, time: time));
  }
  if (candidates.isEmpty) return null;

  final nowMinutes = now.hour * 60 + now.minute;
  final today = candidates.where((candidate) {
    final minutes = candidate.time.hour * 60 + candidate.time.minute;
    return minutes >= nowMinutes;
  }).toList();

  if (today.isNotEmpty) {
    today.sort(_compareCandidates);
    final candidate = today.first;
    return NextDose(
      medicine: candidate.medicine,
      time: candidate.time,
      isTomorrow: false,
    );
  }

  candidates.sort(_compareCandidates);
  final candidate = candidates.first;
  return NextDose(
    medicine: candidate.medicine,
    time: candidate.time,
    isTomorrow: true,
  );
}

int _compareCandidates(
  ({Medicine medicine, TimeOfDay time}) first,
  ({Medicine medicine, TimeOfDay time}) second,
) {
  final firstMinutes = first.time.hour * 60 + first.time.minute;
  final secondMinutes = second.time.hour * 60 + second.time.minute;
  final timeComparison = firstMinutes.compareTo(secondMinutes);
  if (timeComparison != 0) return timeComparison;
  return first.medicine.name.toLowerCase().compareTo(
    second.medicine.name.toLowerCase(),
  );
}
