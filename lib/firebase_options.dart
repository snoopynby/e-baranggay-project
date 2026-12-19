import 'package:firebase_core/firebase_core.dart';

class DefaultFirebaseOptions {
  static const currentPlatform = FirebaseOptions(
    apiKey: String.fromEnvironment('AIzaSyBshbZ8miGA9ET80paTIopKnR1kChwGd2k'),
    appId: String.fromEnvironment('1:687906552760:web:da0cc52ac5a3645476ed4d'),
    messagingSenderId: String.fromEnvironment('687906552760'),
    projectId: String.fromEnvironment('e-barangay-b8b52'),
    authDomain: String.fromEnvironment('e-barangay-b8b52.firebaseapp.com'),
  );
}
