import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/user_profile.dart';
import '../services/notification_service.dart';

class AuthProvider extends ChangeNotifier {
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  late final StreamSubscription<User?> _authSubscription;

  bool isLoggedIn = false;
  bool profileLoaded = false;
  bool _registrationInProgress = false;
  UserProfile? currentUser;
  bool isLoading = false;
  String? error;
  String? profileError;

  AuthProvider({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : _auth = auth ?? FirebaseAuth.instance,
      _firestore = firestore ?? FirebaseFirestore.instance {
    _authSubscription = _auth.userChanges().listen(
      _handleAuthStateChanged,
      onError: (Object exception) {
        error = exception.toString();
        notifyListeners();
      },
    );
    final user = _auth.currentUser;
    if (user != null) {
      unawaited(_handleAuthStateChanged(user));
    }
  }

  String? get currentUserId => _auth.currentUser?.uid;

  Future<bool> login(String email, String password) async {
    if (!_validEmail(email) || password.length < 6) {
      error = 'Enter a valid email and a password of at least 6 characters.';
      notifyListeners();
      return false;
    }

    isLoading = true;
    error = null;
    profileError = null;
    profileLoaded = false;
    currentUser = null;
    notifyListeners();
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw StateError('Firebase sign-in completed without a user.');
      }
      isLoggedIn = true;
      if (!await ensureProfile(user)) {
        final profileFailure =
            profileError ?? 'Unable to load your account profile.';
        try {
          await _auth.signOut();
        } catch (exception, stackTrace) {
          debugPrint(
            'Sign out after profile failure did not complete: $exception',
          );
          debugPrintStack(stackTrace: stackTrace);
        }
        isLoggedIn = _auth.currentUser != null;
        currentUser = null;
        profileLoaded = false;
        error = profileFailure;
        notifyListeners();
        return false;
      }
      return true;
    } on FirebaseAuthException catch (exception) {
      error = _messageForAuthError(exception);
      return false;
    } on FirebaseException catch (exception) {
      error = exception.message ?? exception.toString();
      return false;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> register({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) async {
    final normalizedPhone = phone.trim().replaceAll(RegExp(r'\D'), '');
    if (name.trim().isEmpty ||
        !_validEmail(email) ||
        normalizedPhone.length < 10 ||
        normalizedPhone.length > 13 ||
        password.length < 6) {
      error = 'Please check the registration details.';
      notifyListeners();
      return false;
    }

    isLoading = true;
    _registrationInProgress = true;
    error = null;
    notifyListeners();
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw StateError('Firebase account creation completed without a user.');
      }

      final profile = UserProfile(
        name: name.trim(),
        email: email.trim(),
        phone: normalizedPhone,
      );
      try {
        await user.updateDisplayName(profile.name);
        await _firestore.collection('users').doc(user.uid).set({
          ...profile.toJson(),
          'acceptedTermsAt': FieldValue.serverTimestamp(),
        });
      } catch (exception, stackTrace) {
        var accountRemoved = false;
        try {
          await user.delete();
          accountRemoved = true;
        } catch (deleteException, deleteStackTrace) {
          debugPrint(
            'Could not remove newly created account ${user.uid}: '
            '$deleteException',
          );
          debugPrintStack(stackTrace: deleteStackTrace);
          try {
            await _auth.signOut();
          } catch (signOutException, signOutStackTrace) {
            debugPrint(
              'Could not sign out after registration failure: '
              '$signOutException',
            );
            debugPrintStack(stackTrace: signOutStackTrace);
          }
        }

        isLoggedIn = _auth.currentUser != null;
        profileLoaded = false;
        currentUser = null;
        profileError = exception.toString();
        error = accountRemoved
            ? 'Could not save your profile. The new account was removed; '
                  'please try registering again. Details: $exception'
            : 'Could not save your profile, and account cleanup failed. '
                  'Please contact support before trying again. '
                  'Details: $exception';
        debugPrint(
          'Saving profile failed for newly registered user ${user.uid}: '
          '$exception',
        );
        debugPrintStack(stackTrace: stackTrace);
        return false;
      }

      currentUser = profile;
      isLoggedIn = true;
      profileLoaded = true;
      profileError = null;
      return true;
    } on FirebaseAuthException catch (exception) {
      error = _messageForAuthError(exception);
      return false;
    } on FirebaseException catch (exception) {
      profileLoaded = false;
      profileError = exception.message ?? exception.toString();
      error = profileError;
      return false;
    } catch (exception) {
      error = 'Registration failed. Please try again. Details: $exception';
      return false;
    } finally {
      _registrationInProgress = false;
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    await NotificationService.instance.cancelAll();
    await _auth.signOut();
    isLoggedIn = false;
    profileLoaded = false;
    currentUser = null;
    error = null;
    profileError = null;
    notifyListeners();
  }

  Future<void> _handleAuthStateChanged(User? user) async {
    if (user == null) {
      isLoggedIn = false;
      profileLoaded = false;
      currentUser = null;
      profileError = null;
      notifyListeners();
      return;
    }
    if (profileLoaded && currentUserId == user.uid) return;

    isLoggedIn = true;
    profileLoaded = false;
    currentUser = null;
    profileError = null;
    if (_registrationInProgress) {
      notifyListeners();
      return;
    }
    await ensureProfile(user);
  }

  Future<bool> retryProfileLoad() async {
    final user = _auth.currentUser;
    if (user == null) return false;
    return ensureProfile(user);
  }

  Future<bool> ensureProfile(User user) async {
    isLoggedIn = true;
    profileLoaded = false;
    profileError = null;
    notifyListeners();
    try {
      final reference = _firestore.collection('users').doc(user.uid);
      final snapshot = await reference.get();
      final data = snapshot.data();
      if (data == null) {
        final profile = UserProfile(
          name: user.displayName ?? '',
          email: user.email ?? '',
          phone: user.phoneNumber ?? '',
        );
        await reference.set(profile.toJson());
        currentUser = profile;
      } else {
        currentUser = UserProfile.fromJson(data);
      }
      profileLoaded = true;
      error = null;
      return true;
    } catch (exception, stackTrace) {
      currentUser = null;
      profileLoaded = false;
      profileError = exception is FirebaseException
          ? exception.message ?? exception.toString()
          : exception.toString();
      error = profileError;
      debugPrint(
        'Loading Firebase profile failed for user ${user.uid}: $exception',
      );
      debugPrintStack(stackTrace: stackTrace);
      return false;
    } finally {
      notifyListeners();
    }
  }

  static String _messageForAuthError(FirebaseAuthException exception) {
    return switch (exception.code) {
      'invalid-credential' ||
      'wrong-password' ||
      'user-not-found' => 'The email or password is incorrect.',
      'email-already-in-use' => 'An account already exists for this email.',
      'invalid-email' => 'Enter a valid email address.',
      'weak-password' => 'Choose a stronger password.',
      'network-request-failed' =>
        'Check your internet connection and try again.',
      _ => exception.message ?? 'Authentication failed. Please try again.',
    };
  }

  static bool _validEmail(String value) {
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value);
  }

  @override
  void dispose() {
    unawaited(_authSubscription.cancel());
    super.dispose();
  }
}
