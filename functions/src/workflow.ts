const next: Readonly<Record<string, readonly string[]>> = {
  pending: ['under_review'],
  under_review: ['approved', 'rejected', 'needs_correction'],
  approved: ['processing'],
  processing: ['ready_for_claiming'],
  ready_for_claiming: ['completed'],
};
export function canMove(from: string, to: string, staff: boolean): boolean {
  return staff ? (next[from] ?? []).includes(to) :
    (from === 'pending' && to === 'cancelled') ||
    (from === 'needs_correction' && to === 'pending');
}
