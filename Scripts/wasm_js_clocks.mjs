function unsignedNanos(value) {
  if (typeof value !== "bigint" || BigInt.asUintN(64, value) !== value) {
    throw new RangeError("Clock reading must fit unsigned 64-bit nanoseconds");
  }
  return value;
}

export function monotonic_nanos(host = globalThis) {
  if (typeof host.process?.hrtime?.bigint === "function") {
    return unsignedNanos(host.process.hrtime.bigint());
  }
  if (typeof host.performance?.now !== "function") {
    throw new Error("A monotonic clock is unavailable");
  }
  const milliseconds = host.performance.now();
  if (!Number.isFinite(milliseconds) || milliseconds < 0) {
    throw new RangeError("Invalid monotonic clock reading");
  }
  const whole = Math.trunc(milliseconds);
  const fraction = Math.trunc((milliseconds - whole) * 1_000_000);
  return unsignedNanos(BigInt(whole) * 1_000_000n + BigInt(fraction));
}

function epochMillis(host) {
  if (typeof host.Date?.now !== "function") {
    throw new Error("A realtime clock is unavailable");
  }
  const milliseconds = host.Date.now();
  if (!Number.isSafeInteger(milliseconds)) {
    throw new RangeError("Invalid realtime clock reading");
  }
  return BigInt(milliseconds);
}

export function realtime_nanos(host = globalThis) {
  return unsignedNanos(epochMillis(host) * 1_000_000n);
}

export function realtime_instant(host = globalThis) {
  const milliseconds = epochMillis(host);
  return [milliseconds / 1000n, (milliseconds % 1000n) * 1_000_000n];
}
