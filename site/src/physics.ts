// Small physics helpers for direct manipulation (after Apple's "Designing Fluid Interfaces").

/** Critically damped: the default for UI state (no overshoot). Response ~0.4 s. */
export const SETTLE = { type: "spring", bounce: 0, duration: 0.42 } as const;
/** A touch of bounce, only after a flick that carried momentum. */
export const FLICK = { type: "spring", bounce: 0.18, duration: 0.42 } as const;

/** Where a release with this velocity (px/s) would come to rest, by exponential decay like scrolling. */
export function project(velocity: number, decelerationRate = 0.998): number {
  return ((velocity / 1000) * decelerationRate) / (1 - decelerationRate);
}

/** Progressive resistance past an edge: the further out, the less it follows. */
export function rubberband(overshoot: number, dimension: number, constant = 0.55): number {
  return (overshoot * dimension * constant) / (dimension + constant * Math.abs(overshoot));
}

/** Release velocity (px/s) from the last ~100 ms of pointer samples. */
export function releaseVelocity(samples: { x: number; t: number }[]): number {
  const last = samples[samples.length - 1];
  if (!last) return 0;
  const first = samples.find((s) => last.t - s.t <= 100) ?? last;
  const dt = last.t - first.t;
  return dt > 0 ? ((last.x - first.x) / dt) * 1000 : 0;
}
