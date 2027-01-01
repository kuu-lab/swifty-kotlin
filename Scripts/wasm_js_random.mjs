export function random_seed(host = globalThis) {
  const crypto = host.crypto;
  if (typeof crypto?.getRandomValues !== "function") {
    throw new Error("Web Crypto getRandomValues is unavailable");
  }
  const bytes = new Uint8Array(8);
  try {
    if (crypto.getRandomValues(bytes) !== bytes) {
      throw new Error("Invalid getRandomValues result");
    }
    return new DataView(bytes.buffer).getBigInt64(0, true);
  } finally {
    bytes.fill(0);
  }
}
