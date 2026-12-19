const { test } = require('node:test');
const assert = require('node:assert/strict');
const { canMove } = require('../lib/workflow');

test('staff can advance the entire release workflow', () => {
  const statuses = ['pending', 'under_review', 'approved', 'processing', 'ready_for_claiming', 'completed'];
  for (let i = 1; i < statuses.length; i++) assert.equal(canMove(statuses[i - 1], statuses[i], true), true);
});
test('resident can cancel a pending request and resubmit corrections', () => {
  assert.equal(canMove('pending', 'cancelled', false), true);
  assert.equal(canMove('needs_correction', 'pending', false), true);
  assert.equal(canMove('under_review', 'approved', false), false);
});
test('terminal states prevent reopening by either role', () => {
  for (const status of ['completed', 'rejected', 'cancelled']) {
    for (const staff of [true, false]) assert.equal(canMove(status, 'pending', staff), false);
  }
});
test('staff cannot skip processing or release an unclaimed document early', () => {
  assert.equal(canMove('pending', 'completed', true), false);
  assert.equal(canMove('approved', 'ready_for_claiming', true), false);
});
