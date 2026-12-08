import ParserProofs.WasmTypeImportFunction

namespace ParserProofs.Runtime.WasmTypeImportFunctionScan

open ParserProofs.WasmTypeImportFunction

structure Input where
  words : Array UInt64
  sectionID : UInt8

structure Result where
  valid : UInt8
  bytes : Array UInt64

private def readWord : List Nat → Option (Nat × List Nat)
  | [] => none
  | word :: rest => some (word, rest)

private def readBlob (words : List Nat) : Option (List Nat × List Nat) := do
  let (size, rest) ← readWord words
  let (bytes, tail) := rest.splitAt size
  if bytes.length == size && bytes.all (· < 256) then some (bytes, tail) else none

private def readType (words : List Nat) : Option (FunctionType × List Nat) := do
  let (params, rest) ← readBlob words
  let (results, tail) ← readBlob rest
  some (⟨params, results⟩, tail)

private def readImport (words : List Nat) : Option (FunctionImport × List Nat) := do
  let (moduleName, rest) ← readBlob words
  let (fieldName, indexWords) ← readBlob rest
  let (index, tail) ← readWord indexWords
  some (⟨moduleName, fieldName, index⟩, tail)

private def readRows (read : List Nat → Option (α × List Nat)) (words : List Nat) :
    Option (List α) := do
  let (count, tail) ← readWord words
  let mut remaining := tail
  let mut rows := []
  for _ in [:count] do
    let (row, rest) ← read remaining
    rows := row :: rows
    remaining := rest
  if remaining.isEmpty then some rows.reverse else none

-- @describe word
def run (input : Input) : Result :=
  let words := input.words.toList.map UInt64.toNat
  let encoded := match input.sectionID with
    | 1 => (readRows readType words).map encodeTypes
    | 2 => (readRows readImport words).map encodeImports
    | 3 => some (encodeFunctions words)
    | _ => none
  match encoded with
  | some bytes => ⟨1, (bytes.map UInt64.ofNat).toArray⟩
  | none => ⟨0, #[]⟩

end ParserProofs.Runtime.WasmTypeImportFunctionScan
