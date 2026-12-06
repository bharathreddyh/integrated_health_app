// lib/main.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'firebase_options.dart';
import 'theme/app_theme.dart';
import 'screens/auth/login_screen.dart';
import 'screens/home/home_screen.dart';
import 'screens/home/nurse_home_screen.dart';
import 'screens/home/patient_home_screen.dart';
import 'screens/patient/patient_selection_screen.dart';
import 'screens/patient/patient_registration_screen.dart';
import 'screens/consultation/three_page_consultation_screen.dart';
import 'screens/canvas/canvas_screen.dart';
import 'screens/splash/splash_screen.dart';
import 'models/patient.dart';
import 'services/user_service.dart';
import 'services/whisper_voice_service.dart';
import 'widgets/floating_voice_button.dart';
import 'screens/medical_templates/medical_systems_screen.dart';
import 'screens/patient/visit_history_screen.dart';
import 'screens/endocrine/thyroid_disease_module_screen.dart';
import 'screens/setup/asset_download_screen.dart';
import 'services/model_3d_service.dart';
import 'services/model_catalog_service.dart';
import 'services/firestore_seeder_service.dart';
import 'services/favorites_service.dart';
import 'config/model_3d_config.dart';



import 'dart:async';
import 'services/firebase_ready.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  print('App starting...');

  // Lock the whole app to landscape orientation.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  // Render immediately on first frame — Firebase and all network ops run in background.
  runApp(const ThreeDClinicApp());

  // Background initialization — does NOT block first frame.
  _initInBackground();
}

/// Heavy / network-dependent initialization that must not block the UI.
Future<void> _initInBackground() async {
  // Initialize Firebase first — all Firebase services depend on this.
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    print('Firebase initialized');

    // App Check: attests requests come from the genuine app binary (via
    // Play Integrity on Android) so Storage rules can require request.app
    // without forcing a user sign-in. Release builds use Play Integrity;
    // debug builds use the debug provider (prints a token to register in the
    // Firebase console). Failure here must not block downloads.
    try {
      await FirebaseAppCheck.instance.activate(
        androidProvider:
            kReleaseMode ? AndroidProvider.playIntegrity : AndroidProvider.debug,
      );
      print('App Check activated');
    } catch (e) {
      print('App Check activation failed: $e');
    }

    firebaseReady.complete();
  } catch (e) {
    print('Firebase initialization failed: $e');
    firebaseReady.completeError(e);
  }

  // Sign in anonymously for Firebase Storage access
  try {
    if (FirebaseAuth.instance.currentUser == null) {
      await FirebaseAuth.instance.signInAnonymously();
    }
    print('Firebase auth ready: ${FirebaseAuth.instance.currentUser?.uid}');
  } catch (e) {
    print('Firebase anonymous sign-in failed: $e');
  }

  try {
    final initialized = await WhisperVoiceService.instance.initialize();
    print('Voice service initialized: $initialized');
  } catch (e) {
    print('Voice service init failed: $e');
  }

  // Load favorites
  try {
    await FavoritesService.instance.load();
  } catch (e) {
    print('Favorites load failed: $e');
  }

  // Seed Firestore model_catalog if empty (one-time)
  try {
    final seeder = FirestoreSeederService.instance;
    if (!await seeder.isCatalogSeeded()) {
      final count = await seeder.seedModelCatalog();
      print('Firestore model_catalog seeded: $count models');
    }
  } catch (e) {
    print('Firestore seeding failed: $e');
  }

  // Remote catalog merge DISABLED: the app's model catalog is now fully defined
  // in Model3DConfig, and merging the (stale) Firestore catalog added duplicate
  // cards (e.g. old "Fetus Present" entries beside the new presentation models).
  // Re-enable only after the Firestore model_catalog is cleaned to match.
  // try {
  //   final remoteModels = await ModelCatalogService.instance.fetchRemoteCatalog();
  //   Model3DConfig.mergeRemoteModels(remoteModels);
  //   print('Remote catalog merged: ${remoteModels.length} models');
  // } catch (e) {
  //   print('Remote catalog fetch failed: $e');
  // }
}

class ThreeDClinicApp extends StatelessWidget {
  const ThreeDClinicApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: WhisperVoiceService.instance,
      child: MaterialApp(
        title: '3D Clinic',
        navigatorKey: navigatorKey,  // ADD THIS LINE
        theme: AppTheme.dark,
        darkTheme: AppTheme.dark,
        themeMode: ThemeMode.dark,
        debugShowCheckedModeBanner: false,

        builder: (context, child) {
          return AppBackground(child: child!);
        },

        home: const AuthWrapper(),
        routes: {
          '/login': (context) => const LoginScreen(),
          '/doctor-home': (context) => const HomeScreen(),
          '/nurse-home': (context) => const NurseHomeScreen(),
          '/patient-home': (context) => const PatientHomeScreen(),
          '/patient-selection': (context) => const PatientSelectionScreen(),
          '/patient-registration': (context) => const PatientRegistrationScreen(),
        },
        onGenerateRoute: (settings) {
          // Handle 3-page consultation with patient data
          if (settings.name == '/consultation') {
            final patient = settings.arguments as Patient?;
            if (patient != null) {
              return MaterialPageRoute(
                builder: (context) => ThreePageConsultationScreen(patient: patient),
              );
            }
          }

          // Handle kidney annotation
          if (settings.name == '/kidney') {
            final patient = settings.arguments as Patient?;
            if (patient != null) {
              return MaterialPageRoute(
                builder: (context) => CanvasScreen(patient: patient),
              );
            }
          }
          if (settings.name == '/medical-systems') {
            final args = settings.arguments as Map<String, dynamic>?;
            if (args != null) {
              final patient = args['patient'] as Patient;
              final isQuickMode = args['isQuickMode'] as bool? ?? false;
              return MaterialPageRoute(
                builder: (context) => MedicalSystemsScreen(
                  patient: patient,
                  isQuickMode: isQuickMode,
                ),
              );
            }
          }
          if (settings.name == '/patient-history') {
            final args = settings.arguments as Map<String, dynamic>?;
            if (args != null && args['patient'] != null) {
              final patient = args['patient'] as Patient;
              return MaterialPageRoute(
                builder: (context) => VisitHistoryScreen(patient: patient),
              );
            }
          }

          if (settings.name == '/thyroid-module') {
            final args = settings.arguments as Map<String, dynamic>?;
            if (args != null) {
              final patientId = args['patientId'] as String;
              final patientName = args['patientName'] as String;
              final diseaseId = args['diseaseId'] as String;
              final diseaseName = args['diseaseName'] as String;
              final conditionId = args['conditionId'] as String?;  // ✅ ADD THIS LINE
              return MaterialPageRoute(
                builder: (context) => ThyroidDiseaseModuleScreen(
                  patientId: patientId,
                  patientName: patientName,
                  diseaseId: diseaseId,
                  diseaseName: diseaseName,
                  conditionId: conditionId,  // ✅ ADD THIS LINE
                ),
              );
            }
          }
          return null;
        },
      ),
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool _showSplash = true;
  bool? _setupDone;
  bool? _isLoggedIn;

  @override
  void initState() {
    super.initState();
    _checkStatus();
  }

  Future<void> _checkStatus() async {
    // Show the model download screen on first launch after install. It offers
    // "Skip for Now" and marks setup done when finished or skipped, so it only
    // appears once; skipped models still download on demand when opened.
    final setupDone = await Model3DService.isSetupDone();
    final loggedIn = await UserService.isLoggedIn();
    if (mounted) {
      setState(() {
        _setupDone = setupDone;
        _isLoggedIn = loggedIn;
      });
    }
  }

  void _onSplashComplete() {
    setState(() => _showSplash = false);
  }

  void _onSetupComplete() {
    setState(() => _setupDone = true);
  }

  @override
  Widget build(BuildContext context) {
    // Show splash screen first
    if (_showSplash) {
      return SplashScreen(onComplete: _onSplashComplete);
    }

    // Still loading
    if (_setupDone == null || _isLoggedIn == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    // Show download screen on first launch
    if (!_setupDone!) {
      return AssetDownloadScreen(
        onComplete: _onSetupComplete,
        isFirstLaunch: true,
      );
    }

    // Not logged in
    if (_isLoggedIn != true) {
      return const LoginScreen();
    }

    final user = UserService.currentUser;
    if (user == null) {
      return const LoginScreen();
    }

    switch (user.role) {
      case 'doctor':
        return const HomeScreen();
      case 'nurse':
        return const NurseHomeScreen();
      case 'patient':
        return const PatientHomeScreen();
      default:
        return const LoginScreen();
    }
  }
}