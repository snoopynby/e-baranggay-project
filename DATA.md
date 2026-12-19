# Firestore data dictionary

Firebase Auth owns email credentials and account sessions. Firestore uses Auth UIDs for owners. Callable functions issue authoritative timestamps and write privileged state. A document reference can be reconstructed from its collection and ID. Published content and active services are readable by guests. Rules deny direct browser writes.

| Collection and ID | Fields and types | Purpose |
|---|---|---|
| `users/{uid}`, Auth UID | `name`, `email`, optional `contactNumber`, `role`, `verification`, `privacyPolicyVersion` strings. `active` boolean. `consentAt`, `createdAt`, `updatedAt` timestamps. | Resident profile and current account access. Authorized roles additionally require matching Auth claims. |
| `verificationApplications/{uid}`, Auth UID | `ownerId`, `name`, `address`, `idType`, `fileId`, `status` strings. On review, `remarks`, `reviewerId` strings and `reviewedAt` timestamp. `createdAt` timestamp. | Residency application, owner and protected ID reference. |
| `documentServices/{id}`, server UUID | `name`, `description`, `requirements`, `instructions` strings. `active`, `requiresFile` booleans. `feeCentavos` nullable integer. `updatedAt` timestamp. | Configurable service catalog. Fees use integer centavos. |
| `documentRequests/{id}`, server hash of UID and retry key | `ownerId`, `residentName`, `serviceId`, `serviceName`, `reference`, `purpose`, `status`, optional `remarks` strings. `requirementsSnapshot` string. `feeCentavosSnapshot` nullable integer. `attachmentIds` string array with up to five IDs. `fileId` nullable string retained for older clients. `requiresFile` boolean. `createdAt`, `updatedAt`, optional `completedAt` timestamps. | Transaction and snapshot of requirements in effect when submitted. |
| `documentRequests/{id}/statusHistory/{entry}`, auto ID | `from` nullable status string. `to`, `actor`, `remarks` strings. `createdAt` timestamp. | History of server-authorized transitions. |
| `announcements/{id}`, server UUID | `title`, `description`, `category` strings. `published` boolean. `publishedAt` nullable timestamp. `updatedAt`, optional `archivedAt` timestamps. | Public announcements and staff drafts. |
| `notifications/{id}`, auto ID | `ownerId`, `message` strings. `requestId` nullable string. `read` boolean. `createdAt`, optional `readAt` and `dismissedAt` timestamps. | Owner inbox and soft dismissal. |
| `fileAssets/{id}`, server UUID | `ownerId`, `publicId`, `format`, `originalFileName`, `uploadStatus`, optional `cloudinaryAssetId`, `mimeType`, `resourceType`, `deliveryType` strings. `sizeBytes` integer once stored. `linked` and optional `deleting` booleans. `createdAt` and optional `expiresAt` timestamps. | Private metadata with a cleanup reservation before uploading. |
| `appointmentSlots/{id}`, s + Unix time in milliseconds | `startsAt` timestamp and `available` boolean. | Claim time and reservation lock. |
| `appointments/{requestId}`, request ID | `ownerId`, `requestId`, `status` strings. `slotId` nullable string. `startsAt` nullable timestamp and `updatedAt` timestamp. | Links the resident's request and booked slot. |
| `auditLogs/{id}`, auto ID | `actor`, `actorRole`, `action`, `target` strings. `createdAt` timestamp. | Staff and resident action metadata visible to administrators. |
| `settings/administratorBootstrap`, fixed ID | `uid` string. | Limits bootstrap to one initial administrator. |

```mermaid
erDiagram
  USERS ||--o| VERIFICATION_APPLICATIONS : submits
  USERS ||--o{ DOCUMENT_REQUESTS : owns
  USERS ||--o{ NOTIFICATIONS : receives
  DOCUMENT_SERVICES ||--o{ DOCUMENT_REQUESTS : defines
  DOCUMENT_REQUESTS ||--o{ STATUS_HISTORY : records
  DOCUMENT_REQUESTS ||--o| APPOINTMENTS : schedules
  APPOINTMENT_SLOTS ||--o| APPOINTMENTS : reserves
  DOCUMENT_REQUESTS o|--o{ FILE_ASSETS : attaches
  VERIFICATION_APPLICATIONS o|--|| FILE_ASSETS : identifies
```

Example synthetic service fields entered through the administrator form:

```json
{
  "name": "Certificate of Residency",
  "description": "Synthetic demonstration service",
  "requirements": "Synthetic proof of residence",
  "instructions": "Wait for the claim notice.",
  "feeCentavos": null,
  "active": true,
  "requiresFile": true
}
```

A request created for this service contains an owner UID, the service ID and label snapshot, a B76 reference, pending status and a server timestamp. The transaction links the file and creates a matching status history record. The same submission key under the same UID resolves to the same Firestore document.

The prototype fields stay compatible with existing resident, service and request data. Some proposed brief fields are represented under established names, including `ownerId` for `residentId` and `serviceName` inside a request for `serviceNameSnapshot`. Structured requirements arrays, assigned staff, and separate name fields would require a further schema and screen migration.

Reporting uses composite indexes on request status, service and creation date. Direct reads enforce ownership with Auth UID and require both claim and Firestore role for staff. Existing Flutter-prototype personnel accounts require matching Auth claims before their privileged views can access data.

## Concerns and approvers

A concern stores the reporting resident UID, resident name, category, optional landmark and photo, description, reference number, current status, remarks, and timestamps. Its history subcollection records each status and remark. Residents can read their own reports. Staff, approvers, and administrators can review them. Only approvers and administrators can approve residency or approve and reject document requests. Existing personnel must be assigned the appropriate role through Administration.

Requests also store the validated copy count and preferred claim date. The latter is a calendar date string or null for older requests. It is independent of the confirmed claim appointment.
