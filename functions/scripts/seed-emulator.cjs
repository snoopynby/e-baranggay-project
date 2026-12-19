const { initializeApp } = require('firebase-admin/app');
const { FieldValue, getFirestore } = require('firebase-admin/firestore');

async function main() {
  // Uses your real project ID by default
  const projectId = process.argv[2] ?? 'e-barangay-b8b52'; 
  
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    throw new Error('Use a running Firestore emulator.');
  }

  initializeApp({ projectId });
  const firestore = getFirestore();
  const batch = firestore.batch();

  // ALL YOUR SERVICES FROM THE SCREENSHOT
  const services = {
    'barangay-business-clearance': {
      name: 'Barangay Business Clearance',
      description: 'Required for registering a new business or renewing permits within the barangay.',
      requirements: 'DTI Registration, Lease Contract (if renting), Valid ID',
      instructions: 'Ensure all documents are clear and readable.',
      feeCentavos: 20000,
      active: true,
      requiresFile: true,
    },
    'certificate-of-residency': {
      name: 'Certificate of Residency',
      description: 'Proof of residency for school enrollment or employment requirements.',
      requirements: 'Valid ID, Proof of Billing (Meralco/Water)',
      instructions: 'Processing takes 1-2 business days.',
      feeCentavos: 5000,
      active: true,
      requiresFile: true,
    },
    'first-time-job-seeker': {
      name: 'First Time Job Seeker Certificate',
      description: 'Issued under RA 11261, exempting first-time job seekers from paying fees for government documents.',
      requirements: 'Valid ID, Barangay Certification, Oath of Undertaking',
      instructions: 'Must be processed in person. Bring a valid ID.',
      feeCentavos: 0,
      active: true,
      requiresFile: false,
    },
    'barangay-clearance': {
      name: 'Barangay Clearance',
      description: 'A document issued to residents for employment, business, or other legal purposes.',
      requirements: 'Valid ID, Cedula (Community Tax Certificate)',
      instructions: 'Wait for the claim notice. Bring the original receipt and valid ID upon claiming.',
      feeCentavos: 5000,
      active: true,
      requiresFile: true,
    },
    'certificate-of-indigency': {
      name: 'Certificate of Indigency',
      description: 'A document proving that a resident belongs to the low-income bracket.',
      requirements: 'Valid ID, Certification from Purok Leader',
      instructions: 'This certificate is free of charge but requires an interview.',
      feeCentavos: 0,
      active: true,
      requiresFile: true,
    }
  };

  for (const [id, data] of Object.entries(services)) {
    batch.set(firestore.collection('documentServices').doc(id), {
      ...data,
      updatedAt: FieldValue.serverTimestamp(),
    });
  }

  batch.set(firestore.collection('announcements').doc('demo-advisory'), {
    title: 'Development portal advisory',
    description: 'This announcement is available in the local emulator.',
    category: 'Demo',
    published: true,
    publishedAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });
  
  await batch.commit();
  console.log('Successfully seeded 5 services and 1 announcement into ' + projectId);
}

main().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});