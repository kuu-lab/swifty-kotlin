# Lean parser proofs

Place parser proof modules in this directory. Lake checks every `.lean` file
here and resolves their imports. Modules use the `ParserProofs` prefix, so
`ParserProofs/Example.lean` can be imported as `ParserProofs.Example`.

From the repository root, run:

```bash
cd Sources/LeanParser
lake build
```

Use the Lean version pinned in `lean-toolchain`. Elan selects it automatically
when running Lake from this directory. The build treats warnings as errors,
including proofs that use `sorry`.

Pull requests and the merge queue run the proof build as part of the CI gate.
Nightly verification runs the same proof build.

## Reproduce the parser checks from CI

Run this command from the repository root to generate the type-argument
and function-parameter 791-case oracles and exercise the Swift parser with the
bundled Lean library. Block dispatch also uses the type-argument corpus to
compare the CST, diagnostics, and cursor with the previous Swift block loop:

```bash
bash Scripts/check_lean.sh
```

The script builds the bundled library, checks the proofs, and sets both
oracle paths for the Swift parity suites.

## Batch ABI for Sema, KIR, and code generation

Use `LeanBatchCall` in Swift and `ParserProofs.Runtime.LeanBatch` in Lean.
Resolve each operation's `kswiftk_lean_batch_<operation>` symbol from the same
initialized bundle as the parser. In `Bridge.c`, implement the entry point by
passing its Lean `IO Unit` computation to `run_lean_batch`.

```c
int32_t kswiftk_lean_batch_operation(uint32_t version,
                                    const uint64_t *input, size_t input_count,
                                    uint64_t *output, size_t output_capacity,
                                    size_t *written_count);
```

The ABI version is `1`. Counts and capacities are in 64-bit words. The caller
owns the disjoint buffers for the duration of the synchronous call and supplies
a writable `written_count`. A zero-length input or output may use a null
pointer. Lean reads input by zero-based index and appends output in order. A
read beyond the input or an append beyond capacity fails before accessing that
cell. On success, `written_count` is the number of words produced, including
zero for an empty result. On failure, it is zero when supplied, and the caller
discards any partial output.

| Status | Meaning |
| --- | --- |
| `0` | Success |
| `1` | Unsupported ABI version |
| `2` | Invalid buffer arguments |
| `3` | Input read out of bounds |
| `4` | Output capacity exceeded |
| `5` | Lean computation returned an I/O error |
| `6` | Lean thread initialization failed |

Each operation defines its payload and validates any indices encoded in its
input before using them. A valid negative answer is part of a successful
payload. For example, override default provider resolution returns one word
per root, with `UINT64_MAX` for a root with no provider. Its input is the node
count, the root count, the root indices, then each node's flags, candidate
count, and candidate indices. Flag bits 0 and 1 indicate an explicit default
and an override, respectively.
