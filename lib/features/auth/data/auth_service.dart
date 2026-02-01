import 'package:committee_app/services/database_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // Keep a single instance of GoogleSignIn to avoid multiple instance errors
  final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: ['email', 'profile'],
  );

  // Get current user
  User? get currentUser => _auth.currentUser;

  // Check if user is logged in
  bool get isLoggedIn => currentUser != null;

  // Auth state stream
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  // Sign up with email and password
  Future<UserCredential?> signUp({
    required String email,
    required String password,
    String? displayName,
  }) async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      if (displayName != null && credential.user != null) {
        await credential.user!.updateDisplayName(displayName);
        await credential.user!
            .reload(); // Reload to ensure display name is updated locally
      }

      return credential;
    } on FirebaseAuthException catch (e) {
      throw _handleAuthException(e);
    }
  }

  // Sign in with email and password
  Future<UserCredential?> signIn({
    required String email,
    required String password,
  }) async {
    try {
      return await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      throw _handleAuthException(e);
    }
  }

  // Sign in anonymously
  Future<UserCredential?> signInAnonymously() async {
    try {
      return await _auth.signInAnonymously();
    } on FirebaseAuthException catch (e) {
      throw _handleAuthException(e);
    }
  }

  // Sign in with Google (ROBUST VERSION)
  Future<UserCredential?> signInWithGoogle() async {
    try {
      if (kIsWeb) {
        // Web: Use Popup
        debugPrint('🌐 Using web Google Sign-In');
        final googleProvider = GoogleAuthProvider();
        return await _auth.signInWithPopup(googleProvider);
      } else {
        // Mobile: Use Native Google Sign-In
        debugPrint('📱 Using mobile Google Sign-In');

        // Optional: Force user to pick account again if previous attempts failed
        // await _googleSignIn.signOut();

        // 1. Trigger the authentication flow
        final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();

        // 2. Check if user cancelled the sign-in
        if (googleUser == null) {
          debugPrint('❌ User cancelled Google Sign-In');
          return null;
        }

        // 3. Obtain the auth details (Token exchange)
        final GoogleSignInAuthentication googleAuth =
            await googleUser.authentication;

        // 4. Create a new credential
        final credential = GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken,
        );

        // 5. Sign in to Firebase
        debugPrint('✅ Signing in to Firebase with Google credential');
        return await _auth.signInWithCredential(credential);
      }
    } on FirebaseAuthException catch (e) {
      debugPrint('🔥 FirebaseAuthException: ${e.code} - ${e.message}');
      throw _handleAuthException(e);
    } catch (e) {
      debugPrint('❌ Google Sign-In error: $e');
      debugPrint('Error type: ${e.runtimeType}');

      // Common error: "PlatformException(sign_in_failed, ...)" usually means SHA-1 mismatch
      if (e.toString().contains("sign_in_failed")) {
        throw 'Google Sign-In configuration error. Please verify SHA-1 fingerprints are added to Firebase Console.';
      }
      if (e.toString().contains("network_error")) {
        throw 'Network error during sign-in. Please check your internet connection.';
      }
      if (e.toString().contains("account_exists_with_different_credential")) {
        throw 'An account already exists with this email using a different sign-in method.';
      }

      throw 'Google sign-in failed: ${e.toString()}. Please try again.';
    }
  }

  // Sign out
  Future<void> signOut() async {
    try {
      // Clear local data first
      await DatabaseService.clearAllData();

      // Sign out from Google to allow account switching next time
      if (!kIsWeb) {
        await _googleSignIn.signOut();
      }

      // Sign out from Firebase
      await _auth.signOut();
    } catch (e) {
      debugPrint("Error signing out: $e");
    }
  }

  // Delete account and all data
  Future<void> deleteAccount() async {
    final user = currentUser;
    if (user == null) return;

    try {
      // Clear local data
      await DatabaseService.clearAllData();

      // Revoke Google access token if needed (optional but good practice)
      if (!kIsWeb) {
        await _googleSignIn.disconnect();
      }

      // Delete Firebase user account
      await user.delete();
    } on FirebaseAuthException catch (e) {
      // If requires-recent-login, you might need to re-authenticate here
      throw _handleAuthException(e);
    }
  }

  // Reset password
  Future<void> resetPassword(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      throw _handleAuthException(e);
    }
  }

  // Check if email is verified
  bool get isEmailVerified => currentUser?.emailVerified ?? false;

  // Send email verification
  Future<void> sendEmailVerification() async {
    final user = currentUser;
    if (user != null && !user.emailVerified) {
      await user.sendEmailVerification();
    }
  }

  // Reload user to check verification status
  Future<void> reloadUser() async {
    await currentUser?.reload();
  }

  // Handle Firebase Auth exceptions
  String _handleAuthException(FirebaseAuthException e) {
    switch (e.code) {
      case 'weak-password':
        return 'The password provided is too weak.';
      case 'email-already-in-use':
        return 'An account already exists for that email.';
      case 'user-not-found':
        return 'No account found with this email.';
      case 'wrong-password':
        return 'Incorrect password. Please try again.';
      case 'invalid-credential':
        return 'Incorrect email or password. Please try again.';
      case 'account-exists-with-different-credential':
        return 'An account already exists with the same email address but different sign-in credentials.';
      case 'invalid-email':
        return 'The email address is invalid.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      case 'operation-not-allowed':
        return 'Google Sign-In is not enabled in Firebase Console.';
      default:
        return e.message ?? 'An error occurred. Please try again.';
    }
  }
}
