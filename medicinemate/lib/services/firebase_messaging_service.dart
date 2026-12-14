import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';
import '../utils/fcm_notification_route.dart';
import 'notification_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

class FirebaseMessagingService {
  FirebaseMessagingService._();

  static final FirebaseMessagingService instance = FirebaseMessagingService._();

  StreamSubscription<RemoteMessage>? _messageSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  StreamSubscription<String>? _registrationSubscription;
  StreamSubscription<String>? _unregistrationSubscription;
  bool _isRegistered = false;
  FcmNotificationRoute? _pendingRoute;
  Future<void> Function(FcmNotificationRoute)? _routeHandler;
  final FcmNotificationRouteDeduplicator _deduplicator =
      FcmNotificationRouteDeduplicator();

  bool get isRegistered => _isRegistered;

  Future<void> initialize() async {
    if (!_isSupported || _messageSubscription != null) return;

    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    _messageSubscription = FirebaseMessaging.onMessage.listen(
      NotificationService.instance.showRemoteMessage,
      onError: (Object error) {
        debugPrint(
          'Foreground Firebase message handling failed: ${error.runtimeType}',
        );
      },
    );
    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
      (message) => unawaited(_handleOpenedMessage(message)),
      onError: (Object error) {
        debugPrint(
          'Firebase notification open handling failed: ${error.runtimeType}',
        );
      },
    );
    _registrationSubscription = FirebaseMessaging.instance.onRegistered.listen(
      (installationId) {
        _isRegistered = true;
        unawaited(_saveRegistration(installationId));
      },
      onError: (Object error) {
        debugPrint(
          'Firebase Messaging registration failed: ${error.runtimeType}',
        );
      },
    );
    _unregistrationSubscription = FirebaseMessaging.instance.onUnregistered
        .listen(
          (_) => _isRegistered = false,
          onError: (Object error) {
            debugPrint(
              'Firebase Messaging unregistration failed: ${error.runtimeType}',
            );
          },
        );
    final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
    if (initialMessage != null) {
      await _handleOpenedMessage(initialMessage);
    }
  }

  Future<String?> requestPermissionAndRegister({String? vapidKey}) async {
    if (!_isSupported) {
      throw UnsupportedError(
        'Firebase Messaging is not supported on this platform.',
      );
    }
    if (kIsWeb && (vapidKey == null || vapidKey.trim().isEmpty)) {
      throw ArgumentError(
        'A Web Push VAPID key is required to register this browser.',
      );
    }

    final settings = await FirebaseMessaging.instance.requestPermission();
    if (settings.authorizationStatus == AuthorizationStatus.denied) {
      return null;
    }
    final messaging = FirebaseMessaging.instance;
    final registration = messaging.onRegistered.first;
    await messaging.register(
      vapidKey: kIsWeb ? vapidKey : null,
      serviceWorkerScriptPath: kIsWeb ? 'firebase-messaging-sw.js' : null,
    );
    final installationId = await registration;
    await _saveInstallationId(installationId);
    _isRegistered = true;
    return installationId;
  }

  Future<void> _saveInstallationId(String installationId) async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return;
    await FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('devices')
        .doc(installationId)
        .set({
          'installationId': installationId,
          'updatedAt': FieldValue.serverTimestamp(),
        });
  }

  Future<void> _saveRegistration(String installationId) async {
    try {
      await _saveInstallationId(installationId);
    } on FirebaseException catch (error) {
      debugPrint(
        'Saving Firebase Messaging registration failed: ${error.runtimeType}',
      );
    }
  }

  Future<void> disable() async {
    if (!_isSupported) {
      throw UnsupportedError(
        'Firebase Messaging is not supported on this platform.',
      );
    }

    final messaging = FirebaseMessaging.instance;
    final unregistration = messaging.onUnregistered.first;
    await messaging.unregister();
    final installationId = await unregistration;
    _isRegistered = false;
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId != null) {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .collection('devices')
          .doc(installationId)
          .delete();
    }
  }

  void setRouteHandler(Future<void> Function(FcmNotificationRoute)? handler) {
    _routeHandler = handler;
    final pending = _pendingRoute;
    if (handler != null && pending != null) {
      _pendingRoute = null;
      unawaited(handler(pending));
    }
  }

  Future<void> _handleOpenedMessage(RemoteMessage message) async {
    final route = parseFcmNotificationRoute(
      message.data,
      currentUid: FirebaseAuth.instance.currentUser?.uid,
    );
    if (route == null || !_deduplicator.shouldHandle(route)) return;
    final handler = _routeHandler;
    if (handler == null) {
      _pendingRoute = route;
      return;
    }
    await handler(route);
  }

  bool get _isSupported {
    if (kIsWeb) return true;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.macOS => true,
      _ => false,
    };
  }

  Future<void> dispose() async {
    await _messageSubscription?.cancel();
    await _openedSubscription?.cancel();
    await _registrationSubscription?.cancel();
    await _unregistrationSubscription?.cancel();
    _messageSubscription = null;
    _openedSubscription = null;
    _registrationSubscription = null;
    _unregistrationSubscription = null;
    _isRegistered = false;
    _pendingRoute = null;
    _routeHandler = null;
    _deduplicator.clear();
  }
}
