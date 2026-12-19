import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:e_barangay/services/firebase_portal.dart';
import 'package:e_barangay/app.dart';
import 'package:cloud_functions/cloud_functions.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 1. We are hardcoding the connection directly here to bypass firebase_options.dart
  const firebaseOptions = FirebaseOptions(
    apiKey: 'AIzaSyBshbZ8miGA9ET80paTIopKnR1kChwGd2k',
    appId: '1:687906552760:web:da0cc52ac5a3645476ed4d',
    messagingSenderId: '687906552760',
    projectId: 'e-barangay-b8b52',
    authDomain: 'e-barangay-b8b52.firebaseapp.com',
  );

  // 2. Print it to the terminal so we can see it
  debugPrint("DEBUG: Connecting to Project ID: '${firebaseOptions.projectId}'");

  // 3. Initialize Firebase
  await Firebase.initializeApp(options: firebaseOptions);

  // 4. Emulator check (if you are using it)
  if (const bool.fromEnvironment('USE_EMULATORS')) {
    await auth.useAuthEmulator('localhost', 9099);
    db.useFirestoreEmulator('localhost', 8080);
    FirebaseFunctions.instance.useFunctionsEmulator('localhost', 5001);
  }
  
  // 5. Run the app
  runApp(const ProviderScope(child: PortalApp()));
}