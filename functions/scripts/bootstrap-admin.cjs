const { initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');

async function main() {
  const [projectId, uid] = process.argv.slice(2);
  if (!projectId || !uid) throw new Error('Usage: node scripts/bootstrap-admin.cjs PROJECT_ID UID');
  initializeApp({ projectId });
  const auth = getAuth();
  const db = getFirestore();
  const user = await auth.getUser(uid);
  const profile = db.collection('users').doc(uid);
  if (!user.emailVerified || user.disabled) throw new Error('Use an enabled, verified account.');
  await db.runTransaction(async tx => {
    const data = (await tx.get(profile)).data();
    if (!data || !data.active || !['resident', 'admin'].includes(data.role)) {
      throw new Error('An active profile must already exist.');
    }
    const lock = db.collection('settings').doc('administratorBootstrap');
    const bootstrap = await tx.get(lock);
    if (bootstrap.exists && bootstrap.get('uid') !== uid) throw new Error('The first administrator is already assigned.');
    tx.set(lock, { uid });
    tx.update(profile, { role: 'admin' });
  });
  await auth.setCustomUserClaims(uid, { ...user.customClaims, role: 'admin' });
  console.log('Administrator configured. Sign out and back in to refresh the session.');
}

main().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
