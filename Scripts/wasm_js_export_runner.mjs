import fs from "node:fs";

const [modulePath, exportName] = process.argv.slice(2);
if (!modulePath || !exportName) throw new Error("Expected module path and export name");
const module = new WebAssembly.Module(fs.readFileSync(modulePath));
if (WebAssembly.Module.imports(module).length !== 0) {
  throw new Error("Standalone JS parity module must have no host imports");
}
const matches = WebAssembly.Module.exports(module).filter(({ name }) => name === exportName);
if (matches.length !== 1 || matches[0].kind !== "function") {
  throw new Error(`Expected exactly one function export: ${exportName}`);
}
const fn = new WebAssembly.Instance(module).exports[exportName];
if (fn.length !== 0) throw new Error("JS parity export must take zero arguments");
const result = fn();
if (typeof result !== "bigint") throw new Error("JS parity export must return an i64");
process.stdout.write(result.toString() + "\n");
