import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { after, before, beforeEach, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection,
  deleteDoc,
  doc,
  documentId,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  setDoc,
  Timestamp,
  updateDoc,
  where,
} from 'firebase/firestore';
import { deleteObject, getBytes, ref, uploadBytes } from 'firebase/storage';

const projectId = 'demo-medicinemate-rules';
let environment;

before(async () => {
  environment = await initializeTestEnvironment({
    projectId,
    firestore: {
      rules: await readFile(new URL('../firestore.rules', import.meta.url), 'utf8'),
    },
    storage: {
      rules: await readFile(new URL('../storage.rules', import.meta.url), 'utf8'),
    },
  });
});

after(async () => {
  if (environment) await environment.cleanup();
});

beforeEach(async () => {
  await environment.clearFirestore();
  await environment.clearStorage();
});

function medicine(id = 'medicine-1') {
  return {
    id,
    name: 'Example',
    dosage: '10 mg',
    frequency: 'Once daily',
    time: '8:00 AM',
    foodInstruction: 'After food',
    category: 'Tablet',
    startDate: null,
    doseTimes: [],
    totalStock: 10,
    remainingStock: 8,
    lowStockThreshold: 2,
    isCritical: false,
    notes: '',
    photoBase64: null,
  };
}

function doseLog(id = 'dose-1') {
  return {
    id,
    medicineId: 'medicine-1',
    scheduledTime: '2026-01-02T08:00:00.000',
    actualTime: null,
    status: 'upcoming',
  };
}

function appointment(id = 'appointment-1') {
  return {
    id,
    doctorName: 'Dr. Example',
    reason: 'Review',
    dateTime: '2026-01-02T08:00:00.000',
    location: '',
    notes: '',
  };
}

function refill(id = 'refill-1') {
  return {
    id,
    medicineId: 'medicine-1',
    quantityAdded: 5,
    date: '2026-01-02T08:00:00.000',
    pharmacy: 'Example Pharmacy',
  };
}

function prescription(id = 'prescription-1') {
  return {
    id,
    title: 'Prescription',
    doctorName: 'Dr. Example',
    date: '2026-01-02T08:00:00.000',
    notes: '',
    medicineIds: ['medicine-1'],
    createdAt: '2026-01-02T08:00:00.000',
    thumbBase64: null,
  };
}

async function seedOwnerRecords() {
  const db = environment.authenticatedContext('user-a').firestore();
  await setDoc(doc(db, 'users/user-a'), {
    name: 'A',
    email: 'a@example.test',
    phone: '',
  });
  await setDoc(doc(db, 'users/user-a/medicines/medicine-1'), medicine());
  await setDoc(doc(db, 'users/user-a/doseLogs/dose-1'), doseLog());
  await setDoc(
    doc(db, 'users/user-a/appointments/appointment-1'),
    appointment(),
  );
  await setDoc(doc(db, 'users/user-a/refillRecords/refill-1'), refill());
  await setDoc(
    doc(db, 'users/user-a/prescriptions/prescription-1'),
    {
      ...prescription(),
      storagePath: 'users/user-a/prescriptions/prescription-1.jpg',
      storageContentType: 'image/jpeg',
    },
  );
  await setDoc(
    doc(db, 'users/user-a/prescriptionImages/prescription-1'),
    { imageBase64: 'aGVsbG8=' },
  );
  await setDoc(doc(db, 'users/user-a/devices/device-1'), {
    installationId: 'device-1',
    updatedAt: new Date(),
  });
}

test('denies unauthenticated access to profile and nested health data', async () => {
  const db = environment.unauthenticatedContext().firestore();
  await assertFails(getDoc(doc(db, 'users/user-a')));
  await assertFails(
    setDoc(doc(db, 'users/user-a'), {
      name: 'A',
      email: 'a@example.test',
      phone: '',
    }),
  );
  await assertFails(
    getDoc(doc(db, 'users/user-a/medicines/medicine-1')),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a/medicines/medicine-1'), medicine()),
  );
});

test('denies client access to retired sharing collections', async () => {
  const db = environment.authenticatedContext('user-a').firestore();
  const paths = [
    'caregiverRelationships/relationship-1',
    'caregiverInvitations/invitation-1',
    'caregiverAuditEvents/event-1',
    'caregiverPushEvents/event-1',
    'caregiverRateLimits/rate-limit-1',
  ];

  for (const path of paths) {
    const reference = doc(db, path);
    await assertFails(getDoc(reference));
    await assertFails(setDoc(reference, { id: path.split('/')[1] }));
  }
});

test('isolates profile and every supported nested collection by user', async () => {
  await seedOwnerRecords();
  const db = environment.authenticatedContext('user-b').firestore();
  const paths = [
    'users/user-a',
    'users/user-a/medicines/medicine-1',
    'users/user-a/doseLogs/dose-1',
    'users/user-a/appointments/appointment-1',
    'users/user-a/refillRecords/refill-1',
    'users/user-a/prescriptions/prescription-1',
    'users/user-a/prescriptionImages/prescription-1',
    'users/user-a/devices/device-1',
  ];

  for (const path of paths) {
    await assertFails(getDoc(doc(db, path)));
  }
  await assertFails(
    getDocs(collection(db, 'users/user-a/medicines')),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a/medicines/forged'), medicine('forged')),
  );
  await assertFails(
    updateDoc(doc(db, 'users/user-a/medicines/medicine-1'), {
      remainingStock: 1,
    }),
  );
  await assertFails(
    deleteDoc(doc(db, 'users/user-a/medicines/medicine-1')),
  );
  await assertFails(
    deleteDoc(doc(db, 'users/user-a/doseLogs/dose-1')),
  );
});

test('accepts app-shaped records and rejects malformed or unexpected fields', async () => {
  const db = environment.authenticatedContext('user-a').firestore();
  await setDoc(doc(db, 'users/user-a'), {
    name: 'A',
    email: 'a@example.test',
    phone: '',
  });
  await setDoc(doc(db, 'users/user-a/medicines/medicine-1'), medicine());
  await setDoc(doc(db, 'users/user-a/doseLogs/dose-1'), doseLog());
  await setDoc(
    doc(db, 'users/user-a/appointments/appointment-1'),
    appointment(),
  );
  await setDoc(doc(db, 'users/user-a/refillRecords/refill-1'), refill());
  await setDoc(
    doc(db, 'users/user-a/prescriptions/prescription-1'),
    prescription(),
  );
  await setDoc(
    doc(db, 'users/user-a/prescriptionImages/prescription-1'),
    { imageBase64: 'aGVsbG8=' },
  );
  await setDoc(doc(db, 'users/user-a/devices/device-1'), {
    installationId: 'device-1',
    updatedAt: new Date(),
  });

  await assertFails(
    setDoc(doc(db, 'users/user-a'), {
      name: 'A',
      email: 'a@example.test',
      phone: '',
      userId: 'user-b',
    }),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a'), {
      name: 'A',
      email: 'a@example.test',
    }),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a/medicines/bad-stock'), {
      ...medicine('bad-stock'),
      remainingStock: -1,
    }),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a/medicines/forged-owner'), {
      ...medicine('forged-owner'),
      userId: 'user-b',
    }),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a/medicines/bad-dose-times'), {
      ...medicine('bad-dose-times'),
      doseTimes: '8:00 AM',
    }),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a/medicines/extra-field'), {
      ...medicine('extra-field'),
      isAdmin: true,
    }),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a/medicines/wrong-id'), medicine('another-id')),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a/doseLogs/bad-dose'), {
      ...doseLog('bad-dose'),
      status: 'unrecognized',
    }),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a/doseLogs/orphan-dose'), {
      ...doseLog('orphan-dose'),
      medicineId: 'not-present',
    }),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a/refillRecords/bad-refill'), {
      ...refill('bad-refill'),
      quantityAdded: 0,
    }),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a/prescriptions/bad-prescription'), {
      ...prescription('bad-prescription'),
      unexpected: 'field',
    }),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a/prescriptionImages/orphan-image'), {
      imageBase64: 'aGVsbG8=',
    }),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a/devices/wrong-device-id'), {
      installationId: 'different-id',
      updatedAt: new Date(),
    }),
  );
  await assertFails(
    setDoc(doc(db, 'users/user-a/unknown/private'), { data: 'not supported' }),
  );
});

test('keeps record identities stable and refill history append-only', async () => {
  await seedOwnerRecords();
  const db = environment.authenticatedContext('user-a').firestore();

  await assertFails(
    updateDoc(doc(db, 'users/user-a/medicines/medicine-1'), {
      id: 'different-id',
    }),
  );
  await assertFails(
    updateDoc(doc(db, 'users/user-a/doseLogs/dose-1'), {
      medicineId: 'different-medicine',
    }),
  );
  await assertFails(
    updateDoc(doc(db, 'users/user-a/refillRecords/refill-1'), {
      quantityAdded: 100,
    }),
  );
});

test('history queries can read both ISO-string and legacy Timestamp schedules', async () => {
  await environment.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const logs = collection(db, 'users/user-a/doseLogs');
    await setDoc(doc(logs, 'string-schedule'), {
      ...doseLog('string-schedule'),
      scheduledTime: '2024-06-01T08:00:00.000',
    });
    await setDoc(doc(logs, 'timestamp-schedule'), {
      ...doseLog('timestamp-schedule'),
      scheduledTime: Timestamp.fromDate(new Date('2024-06-02T08:00:00.000Z')),
    });
  });

  const db = environment.authenticatedContext('user-a').firestore();
  const logs = collection(db, 'users/user-a/doseLogs');
  const strings = await getDocs(
    query(
      logs,
      where('scheduledTime', '>=', ''),
      where('scheduledTime', '<', '\uf8ff'),
      orderBy('scheduledTime', 'desc'),
      orderBy(documentId(), 'desc'),
      limit(50),
    ),
  );
  const timestamps = await getDocs(
    query(
      logs,
      where(
        'scheduledTime',
        '>=',
        Timestamp.fromDate(new Date('0001-01-01T00:00:00.000Z')),
      ),
      where(
        'scheduledTime',
        '<=',
        Timestamp.fromDate(new Date('9999-12-31T23:59:59.000Z')),
      ),
      orderBy('scheduledTime', 'desc'),
      orderBy(documentId(), 'desc'),
      limit(50),
    ),
  );

  assert.deepEqual(strings.docs.map((document) => document.id), [
    'string-schedule',
  ]);
  assert.deepEqual(timestamps.docs.map((document) => document.id), [
    'timestamp-schedule',
  ]);
});

test('allows an owner to read and update their own valid profile and records', async () => {
  await seedOwnerRecords();
  const db = environment.authenticatedContext('user-a').firestore();

  await assertSucceeds(getDoc(doc(db, 'users/user-a')));
  await assertSucceeds(getDocs(collection(db, 'users/user-a/medicines')));
  await assertSucceeds(
    updateDoc(doc(db, 'users/user-a/medicines/medicine-1'), {
      remainingStock: 7,
    }),
  );
  await assertSucceeds(
    updateDoc(doc(db, 'users/user-a/doseLogs/dose-1'), {
      status: 'taken',
      actualTime: '2026-01-02T08:05:00.000',
    }),
  );
  await assertSucceeds(
    updateDoc(doc(db, 'users/user-a/appointments/appointment-1'), {
      notes: 'Updated',
    }),
  );
  await assertSucceeds(
    updateDoc(doc(db, 'users/user-a/prescriptions/prescription-1'), {
      notes: 'Updated',
    }),
  );
});

test('restricts prescription Storage access to the owning user and allowed files', async () => {
  const ownerStorage = environment.authenticatedContext('user-a').storage();
  const otherStorage = environment.authenticatedContext('user-b').storage();
  const unauthStorage = environment.unauthenticatedContext().storage();
  const ownerFile = ref(ownerStorage, 'users/user-a/prescriptions/photo.jpg');
  const bytes = new Uint8Array([1, 2, 3]);

  await assertSucceeds(
    uploadBytes(ownerFile, bytes, { contentType: 'image/jpeg' }),
  );
  await assertSucceeds(getBytes(ownerFile));
  await assertFails(
    getBytes(ref(otherStorage, 'users/user-a/prescriptions/photo.jpg')),
  );
  await assertFails(
    deleteObject(ref(otherStorage, 'users/user-a/prescriptions/photo.jpg')),
  );
  await assertFails(
    uploadBytes(
      ref(otherStorage, 'users/user-a/prescriptions/other.jpg'),
      bytes,
      { contentType: 'image/jpeg' },
    ),
  );
  await assertFails(
    uploadBytes(
      ref(unauthStorage, 'users/user-a/prescriptions/anonymous.jpg'),
      bytes,
      { contentType: 'image/jpeg' },
    ),
  );
  await assertFails(
    uploadBytes(
      ref(ownerStorage, 'users/user-a/prescriptions/not-image.txt'),
      bytes,
      { contentType: 'text/plain' },
    ),
  );
  await assertFails(
    uploadBytes(
      ref(ownerStorage, 'users/user-a/prescriptions/too-large.jpg'),
      new Uint8Array(10 * 1024 * 1024),
      { contentType: 'image/jpeg' },
    ),
  );
  await assertSucceeds(deleteObject(ownerFile));
});
