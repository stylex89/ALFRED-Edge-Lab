// Provisional standalone radial estimate. Samples are normalized [-1, 1] axis coordinates.
// No HID operations: this module only processes data supplied by a caller.
export function recommendDeadzone(neutral, releases, { margin = 0.005, percentile = 0.99, minNeutral = 100, minReleases = 8 } = {}) {
  if (!Number.isFinite(margin) || margin < 0 || margin > 0.2 || !Number.isFinite(percentile) || percentile < 0.5 || percentile > 1 || !Number.isInteger(minNeutral) || !Number.isInteger(minReleases) || minNeutral < 1 || minReleases < 1) throw new RangeError('Invalid estimator options');
  if (!Array.isArray(neutral) || !Array.isArray(releases) || neutral.length < minNeutral || releases.length < minReleases) throw new RangeError('Insufficient neutral or release samples');
  const radii = (points) => points.map(p => {
    if (!Array.isArray(p) || p.length !== 2 || p.some(x => !Number.isFinite(x) || Math.abs(x) > 1)) throw new TypeError('Expected normalized [x,y]');
    return Math.hypot(...p);
  }).sort((a,b)=>a-b);
  const a = radii(neutral), b = radii(releases);
  const q = arr => arr[Math.ceil(percentile * arr.length)-1];
  const neutralRadius = q(a), releaseRadius = q(b);
  const proposed = Math.max(neutralRadius, releaseRadius) + margin;
  return { neutralRadius, releaseRadius, margin, sampleCounts: { neutral:a.length, releases:b.length }, percentile, candidatePercent: proposed <= 0.2 ? Math.ceil(proposed*100) : null, requiresReview: proposed > 0.2, method: 'prototype radial percentile + margin; confirm with timed capture and game test' };
}
