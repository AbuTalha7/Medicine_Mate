import '../models/appointment.dart';
import '../models/dose_log.dart';
import '../models/medicine.dart';
import '../models/prescription.dart';
import '../models/refill_record.dart';
import 'dose_schedule.dart';

class DemoDataBundle {
  final List<Medicine> medicines;
  final List<DoseLog> doseLogs;
  final List<Appointment> appointments;
  final List<RefillRecord> refills;
  final List<Prescription> prescriptions;
  final Map<String, String> prescriptionImages;

  const DemoDataBundle({
    required this.medicines,
    required this.doseLogs,
    required this.appointments,
    required this.refills,
    required this.prescriptions,
    required this.prescriptionImages,
  });
}

DemoDataBundle generateDemoData({
  required String photoBase64,
  String? prescriptionThumbnailBase64,
  DateTime? now,
}) {
  final current = (now ?? DateTime.now()).toLocal();
  final today = DateTime(current.year, current.month, current.day);
  final medicines = <Medicine>[
    _medicine(
      id: 'demo-panadol',
      name: 'Panadol',
      dosage: '500 mg',
      frequency: 'Twice daily',
      time: '8:00 AM',
      foodInstruction: 'After food',
      category: 'Tablet',
      stock: 24,
      totalStock: 30,
      photoBase64: photoBase64,
    ),
    _medicine(
      id: 'demo-metformin',
      name: 'Metformin',
      dosage: '500 mg',
      frequency: 'Twice daily',
      time: '8:30 AM',
      foodInstruction: 'With food',
      category: 'Tablet',
      stock: 34,
      totalStock: 60,
      photoBase64: photoBase64,
    ),
    _medicine(
      id: 'demo-insulin',
      name: 'Insulin',
      dosage: '10 units',
      frequency: 'Once daily',
      time: '7:00 AM',
      foodInstruction: 'As directed',
      category: 'Injection',
      stock: 12,
      totalStock: 20,
      critical: true,
      photoBase64: photoBase64,
    ),
    _medicine(
      id: 'demo-vitamin-d',
      name: 'Vitamin D',
      dosage: '1000 IU',
      frequency: 'Once daily',
      time: '9:00 AM',
      foodInstruction: 'With food',
      category: 'Supplement',
      stock: 18,
      totalStock: 30,
      photoBase64: photoBase64,
    ),
    _medicine(
      id: 'demo-amoxicillin',
      name: 'Amoxicillin',
      dosage: '500 mg',
      frequency: 'Three times daily',
      time: '7:00 AM',
      foodInstruction: 'As directed',
      category: 'Capsule',
      stock: 16,
      totalStock: 21,
      photoBase64: photoBase64,
    ),
    _medicine(
      id: 'demo-calcium',
      name: 'Calcium',
      dosage: '600 mg',
      frequency: 'Custom',
      time: '1:00 PM',
      foodInstruction: 'With food',
      category: 'Supplement',
      stock: 3,
      totalStock: 30,
      lowStockThreshold: 5,
      photoBase64: photoBase64,
    ),
  ];

  final logs = <DoseLog>[];
  for (var dayIndex = 0; dayIndex < 14; dayIndex++) {
    final day = DateTime(today.year, today.month, today.day - 14 + dayIndex);
    for (final medicine in medicines) {
      for (final dose in generateDailyDoses(medicine, day)) {
        var status = DoseStatus.taken;
        if (dayIndex == 3 &&
            medicine.id == 'demo-metformin' &&
            dose.id.endsWith('_0')) {
          status = DoseStatus.missed;
        } else if (dayIndex == 6 &&
            medicine.id == 'demo-vitamin-d' &&
            dose.id.endsWith('_0')) {
          status = DoseStatus.skipped;
        } else if (dayIndex == 8 &&
            medicine.id == 'demo-calcium' &&
            dose.id.endsWith('_0')) {
          status = DoseStatus.missed;
        }

        logs.add(
          DoseLog(
            id: dose.id,
            medicineId: dose.medicineId,
            scheduledTime: dose.scheduledTime,
            actualTime: status == DoseStatus.taken
                ? dose.scheduledTime.add(Duration(minutes: 5 + (dayIndex % 20)))
                : null,
            status: status,
          ),
        );
      }
    }
  }

  final appointments = [
    Appointment(
      id: 'demo-appointment-1',
      doctorName: 'Dr. Sara Ali',
      reason: 'Medication review',
      dateTime: DateTime(today.year, today.month, today.day + 2, 10),
      location: 'City Medical Center',
      notes: 'Bring an updated medicine list.',
    ),
    Appointment(
      id: 'demo-appointment-2',
      doctorName: 'Dr. Ahmed Khan',
      reason: 'Routine check-up',
      dateTime: DateTime(today.year, today.month, today.day + 9, 14, 30),
      location: 'Health Clinic',
      notes: '',
    ),
  ];

  final refills = [
    RefillRecord(
      id: 'demo-refill-1',
      medicineId: 'demo-panadol',
      quantityAdded: 20,
      date: today.subtract(const Duration(days: 9)),
      pharmacy: 'City Pharmacy',
    ),
    RefillRecord(
      id: 'demo-refill-2',
      medicineId: 'demo-insulin',
      quantityAdded: 10,
      date: today.subtract(const Duration(days: 5)),
      pharmacy: 'Care Pharmacy',
    ),
    RefillRecord(
      id: 'demo-refill-3',
      medicineId: 'demo-calcium',
      quantityAdded: 30,
      date: today.subtract(const Duration(days: 2)),
      pharmacy: 'City Pharmacy',
    ),
  ];

  final prescriptionThumbnail = prescriptionThumbnailBase64 ?? photoBase64;
  final prescriptions = [
    Prescription(
      id: 'demo-prescription-1',
      title: 'Annual health check',
      doctorName: 'Dr. Sara Ali',
      date: today.subtract(const Duration(days: 6)),
      notes: 'Take medicines after meals.',
      medicineIds: const ['demo-panadol', 'demo-vitamin-d'],
      createdAt: today.subtract(const Duration(days: 6)),
      thumbBase64: prescriptionThumbnail,
    ),
    Prescription(
      id: 'demo-prescription-2',
      title: 'Medication review',
      doctorName: 'Dr. Ahmed Khan',
      date: today.subtract(const Duration(days: 20)),
      notes: 'Review the updated schedule at the next visit.',
      medicineIds: const ['demo-metformin', 'demo-insulin'],
      createdAt: today.subtract(const Duration(days: 20)),
      thumbBase64: prescriptionThumbnail,
    ),
  ];

  return DemoDataBundle(
    medicines: medicines,
    doseLogs: logs,
    appointments: appointments,
    refills: refills,
    prescriptions: prescriptions,
    prescriptionImages: {
      for (final prescription in prescriptions) prescription.id: photoBase64,
    },
  );
}

Medicine _medicine({
  required String id,
  required String name,
  required String dosage,
  required String frequency,
  required String time,
  required String foodInstruction,
  required String category,
  required int stock,
  required int totalStock,
  required String photoBase64,
  int lowStockThreshold = 10,
  bool critical = false,
}) {
  return Medicine(
    id: id,
    name: name,
    dosage: dosage,
    frequency: frequency,
    time: time,
    foodInstruction: foodInstruction,
    category: category,
    remainingStock: stock,
    totalStock: totalStock,
    lowStockThreshold: lowStockThreshold,
    isCritical: critical,
    photoBase64: photoBase64,
  );
}
