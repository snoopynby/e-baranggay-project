# Verification

Flutter 3.32.8 and Dart 3.8.1 were used for the Flutter checks. Backend tests ran with synthetic records.

| Check | Result |
|---|---|
| Flutter dependency resolution | Passed with the included lockfile |
| Flutter analysis | Passed with zero issues |
| Flutter widget tests | Four passed. Home, palette, consequential action confirmation, and document form validation and review |
| Flutter Web build | Passed with synthetic emulator configuration |
| Backend compilation and workflow tests | TypeScript compilation and four workflow tests passed |
| Firebase Auth and Firestore emulator checks | Five passed. Ownership, role claims, request deduplication and review, approver-only verification, attachment linking and report filters, concern history and inbox updates |

The emulated backend tests invoke the callable handler using verified emulator identities. HTTP hosting deployment, real Firebase email delivery, and live Cloudinary uploads and private downloads remain unverified.

## Paper walkthrough

1. Register a synthetic resident, verify its email, and submit residency evidence under Profile. Approve it as an authorized approver.
2. As resident, choose an active service under Requests. Enter purpose, copies and preferred claim date. Review, return to edit, then submit.
3. As staff, review the request and record remarks. As approver, approve it. As resident, confirm the status and Inbox update. The preferred claim date is a preference. The appointment becomes confirmed when booked from an available slot.
4. As resident, submit a concern. As staff, choose Under Review, then Resolved or Closed, with remarks. Confirm the status history and Inbox as the resident.
5. Publish a test announcement as staff. Open Announcements as a guest. Use the administrator account to check service and account management.
