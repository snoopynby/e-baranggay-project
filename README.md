# e-Barangay · Simple Flutter Web project

Barangay 76-A, Bucana, Davao City. Open the extracted folder containing **pubspec.yaml** in VS Code. This is the project root.

```text
e-barangay/
├─ lib/
│  ├─ main.dart
│  ├─ app.dart
│  ├─ firebase_options.dart
│  ├─ theme.dart
│  ├─ screens/
│  ├─ services/
│  └─ widgets/
├─ assets/
├─ test/
├─ web/
├─ functions/
├─ firestore.rules
├─ firestore.indexes.json
├─ firebase.json
└─ pubspec.yaml
```

The interface uses a Flutter navigation drawer, compact tabs, ordinary forms and lists. The sample supplied project metadata and dependency files. Its Dart screens and screenshots were unavailable. This package targets Web. It uses Firebase Authentication and Firestore in place of the MySQL and REST approach originally proposed in Chapter 1.

| Chapter 1 function | Where to find it |
|---|---|
| Resident account and profile | Sign in, Register, Dashboard → Profile. Email verification, recovery, profile editing and residency verification. |
| Document request | Services lists active services and requirements. Residents with verified residency submit in Dashboard → Requests. The form collects purpose, copies, preferred claim date and required attachments, then shows a review step. |
| Status and notifications | Requests supports search, filtering, status history, remarks, corrections and claim appointments. Inbox shows status updates, an unread count, and a mark-all-as-read action. |
| Concerns and complaints | Dashboard → Concerns. Pick a category, enter details and optionally attach a photo. The resident can follow the status and staff remarks. |
| Announcements | The public Announcements page shows published posts. Staff can create or edit posts and control publication. |
| Staff and admin management | Staff review workflows and record remarks. Approvers and admins decide residency and document approvals. Admins manage services and accounts. Overview includes reports and workload counts. |

## Run with your Firebase project

In PowerShell, first go to the folder with `pubspec.yaml`. Use Flutter 3.32.8 or a compatible SDK, Node.js 22, Firebase CLI and FlutterFire CLI. Enable Email/Password in Firebase Authentication, create a Firestore database, and add your testing and hosting domains to Auth authorized domains.

```powershell
flutter pub get
npm install --global firebase-tools
dart pub global activate flutterfire_cli
firebase login
flutterfire configure --project YOUR_PROJECT_ID --platforms web
npm --prefix functions ci
firebase functions:secrets:set CLOUDINARY_URL --project YOUR_PROJECT_ID
firebase deploy --only firestore,functions --project YOUR_PROJECT_ID
flutter run -d chrome
```

Use your e-Barangay Firebase project ID. The uploaded lab sample's settings belong to a different project. Use the Cloudinary URL for an environment that supports authenticated delivery. Keep the Cloudinary secret inside Firebase Secret Manager. Live Cloud Functions and Secret Manager require the Blaze plan. Hosting alone serves the frontend. If you are currently on Spark, use the local emulator option for a demo or configure Blaze for the live backend.

Register the first account, verify its email and finish creating its profile. Residents submit their IDs from Profile after verifying their email. From an authorized Google Cloud CLI session, run `gcloud auth application-default login` and then `node functions/scripts/bootstrap-admin.cjs YOUR_PROJECT_ID USER_UID`. Sign out and back in. On Administration, add the approved document services and assign roles using `staff` or `approver` to the appropriate registered users. Populate official requirements and fees only after checking with the barangay.

To publish the configured app:

```powershell
flutter build web
firebase deploy --only hosting --project YOUR_PROJECT_ID
```

## Optional local demo

For the local Auth, Firestore and Functions emulators, install Java 21. Alongside the backend setup, create `functions/.secret.local` containing a development `CLOUDINARY_URL`. Use synthetic records. A placeholder URL is sufficient for local workflows that skip uploads.

```powershell
npm --prefix functions ci
npm --prefix functions run build
firebase emulators:start --project demo-e-barangay --only auth,firestore,functions
```

In a second terminal, with the bundled `lib/firebase_options.dart` still in place:

```powershell
$env:FIRESTORE_EMULATOR_HOST='localhost:8080'
node functions/scripts/seed-emulator.cjs demo-e-barangay
flutter run -d chrome --dart-define=USE_EMULATORS=true --dart-define=FIREBASE_PROJECT_ID=demo-e-barangay --dart-define=FIREBASE_API_KEY=demo --dart-define=FIREBASE_APP_ID=1:123456789:web:abcdef --dart-define=FIREBASE_MESSAGING_SENDER_ID=123456789
```

Before public use, verify private upload and download with your Cloudinary account, approve the privacy notice, and set the barangay's document retention policy. See TEST_RESULTS.md for the checks run on this package.

[Firebase setup for Flutter](https://firebase.google.com/docs/flutter/setup) · [Firebase Functions setup](https://firebase.google.com/docs/functions/get-started) · [Cloudinary access controls](https://cloudinary.com/documentation/control_access_to_media)
