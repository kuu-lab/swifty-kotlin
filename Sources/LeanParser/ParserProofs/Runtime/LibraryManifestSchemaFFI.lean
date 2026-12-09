import ParserProofs.LibraryManifestSchema

namespace ParserProofs.Runtime.LibraryManifestSchemaFFI

open ParserProofs.LibraryManifestSchema

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def missing : UInt64 := 0xffffffffffffffff

private def readText (context : USize) (count start : Nat) : IO (Option String × Nat) := do
  if start >= count then throw (IO.userError "missing manifest string length")
  let length := readInput context (UInt64.ofNat start)
  let first := start + 1
  if length == missing then return (none, first)
  let endIndex := first + length.toNat
  if endIndex > count then throw (IO.userError "truncated manifest string")
  let mut bytes := ByteArray.empty
  for index in [first:endIndex] do
    let word := readInput context (UInt64.ofNat index)
    if word > 255 then throw (IO.userError "invalid manifest string byte")
    bytes := bytes.push word.toUInt8
  let some text := String.fromUTF8? bytes | throw (IO.userError "invalid manifest UTF-8")
  return (some text, endIndex)

private def textPresence (word : UInt64) : IO TextPresence :=
  match word with
  | 0 => pure .missing
  | 1 => pure .empty
  | 2 => pure .nonempty
  | _ => throw (IO.userError "invalid manifest text presence")

private def profileCode : Profile → UInt64
  | .full => 0
  | .minimal => 1

private def diagnosticCode : Diagnostic → UInt64
  | .missingFormatVersion => 1
  | .unsupportedFormatVersion => 2
  | .missingModuleName => 3
  | .emptyModuleName => 4
  | .missingLanguageVersion => 5
  | .unsupportedLanguageVersion => 6
  | .missingLibraryTarget => 7
  | .missingStdlibTarget => 8
  | .targetMismatch => 9
  | .wrongStdlibKind => 10
  | .unknownStdlibProfile => 11
  | .missingStdlibHash => 12
  | .stdlibHashMismatch => 13
  | .emptyCompilerVersion => 14

/-- The output starts with a status (0: needs hash, 1: rejected, 2: accepted)
    and a profile code, followed by diagnostics encoded as (code * 2 + isError). -/
@[export kswiftk_lean_library_manifest_schema_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount < 12 then return missing
  let isStdlib := readInput context 0
  let hasFormat := readInput context 1
  let format := readInput context 2
  if isStdlib > 1 || hasFormat > 1 then return missing
  let moduleName ← textPresence (readInput context 3)
  let compilerVersion ← textPresence (readInput context 4)
  let (languageVersion, index) ← readText context inputCount.toNat 5
  let (target, index) ← readText context inputCount.toNat index
  let (libraryKind, index) ← readText context inputCount.toNat index
  let (stdlibProfile, index) ← readText context inputCount.toNat index
  let (stdlibHash, index) ← readText context inputCount.toNat index
  let (currentTarget, index) ← readText context inputCount.toNat index
  let (bundledHash, index) ← readText context inputCount.toNat index
  if index != inputCount.toNat then return missing
  let some currentTarget := currentTarget | return missing
  let manifest : Manifest := {
    formatVersion := if hasFormat == 1 then some format else none
    moduleName, compilerVersion, languageVersion, target, libraryKind, stdlibProfile, stdlibHash
  }
  match plan manifest currentTarget (isStdlib == 1) bundledHash with
  | .needsHash profile =>
    writeOutput context 0 0
    writeOutput context 1 (profileCode profile)
    return 2
  | .complete profile diagnostics =>
    writeOutput context 0 (if accepted diagnostics then 2 else 1)
    writeOutput context 1 (profileCode profile)
    for (diagnostic, index) in diagnostics.zipIdx do
      let errorBit := if diagnostic.isError then 1 else 0
      writeOutput context (UInt64.ofNat (index + 2)) (2 * diagnosticCode diagnostic + errorBit)
    return UInt64.ofNat (diagnostics.length + 2)

end ParserProofs.Runtime.LibraryManifestSchemaFFI
