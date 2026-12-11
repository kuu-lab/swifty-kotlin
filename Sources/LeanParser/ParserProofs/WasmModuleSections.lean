import ParserProofs.LEB128

set_option warningAsError true

namespace ParserProofs.WasmModuleSections

open ParserProofs.LEB128 (encodeUnsigned)

structure Export where
  name : List Nat
  kind : Nat
  index : Nat
  deriving DecidableEq

def encodeName (name : List Nat) : List Nat :=
  encodeUnsigned name.length ++ name

def encodeExport (entry : Export) : List Nat :=
  encodeName entry.name ++ [entry.kind] ++ encodeUnsigned entry.index

def exportEntries (entries : List Export) (memoryName : Option (List Nat)) : List Export :=
  entries ++ (memoryName.map (fun name => (⟨name, 2, 0⟩ : Export))).toList

def encodeVector (encode : α → List Nat) (values : List α) : List Nat :=
  encodeUnsigned values.length ++ values.flatMap encode

def encodeExports (entries : List Export) (memoryName : Option (List Nat)) : List Nat :=
  encodeVector encodeExport (exportEntries entries memoryName)

def tableZeroOffset : List Nat := [0x41, 0x00, 0x0B]

def encodeElements (indices : List Nat) : Option (List Nat) :=
  if indices.isEmpty then none
  else some ([1, 0] ++ tableZeroOffset ++ encodeVector encodeUnsigned indices)

private def readUnsigned : List Nat → Option (Nat × List Nat)
  | [] => none
  | byte :: rest =>
    if byte < 128 then some (byte, rest)
    else (readUnsigned rest).map fun (value, tail) => (byte % 128 + 128 * value, tail)

private theorem readUnsigned_append (value : Nat) (tail : List Nat) :
    readUnsigned (encodeUnsigned value ++ tail) = some (value, tail) := by
  induction value using encodeUnsigned.induct with
  | case1 value copy small =>
    change value < 128 at small
    rw [encodeUnsigned.eq_1, ite_eq_left small]
    simp [readUnsigned, small]
  | case2 value copy large ih =>
    change ¬value < 128 at large
    change readUnsigned (encodeUnsigned (value / 128) ++ tail) = some (value / 128, tail) at ih
    rw [encodeUnsigned.eq_1, ite_eq_right large]
    have more : ¬value % 128 + 128 < 128 := by omega
    simp [readUnsigned, more, ih, Nat.mod_add_div]

private def readName (bytes : List Nat) : Option (List Nat × List Nat) := do
  let (length, rest) ← readUnsigned bytes
  return (rest.take length, rest.drop length)

private theorem readName_append (name tail : List Nat) :
    readName (encodeName name ++ tail) = some (name, tail) := by
  simp [readName, encodeName, List.append_assoc, readUnsigned_append]

private def readExport (bytes : List Nat) : Option (Export × List Nat) := do
  let (name, kind :: rest) ← readName bytes | none
  let (index, tail) ← readUnsigned rest
  return (⟨name, kind, index⟩, tail)

private theorem readExport_append (entry : Export) (tail : List Nat) :
    readExport (encodeExport entry ++ tail) = some (entry, tail) := by
  cases entry
  simp [readExport, encodeExport, List.append_assoc, readName_append, readUnsigned_append]

private def readItems (read : List Nat → Option (α × List Nat)) :
    Nat → List Nat → Option (List α × List Nat)
  | 0, bytes => some ([], bytes)
  | count + 1, bytes => do
    let (value, rest) ← read bytes
    let (values, tail) ← readItems read count rest
    return (value :: values, tail)

private theorem readItems_append (encode : α → List Nat) (read : List Nat → Option (α × List Nat))
    (roundtrip : ∀ value tail, read (encode value ++ tail) = some (value, tail))
    (values : List α) (tail : List Nat) :
    readItems read values.length (values.flatMap encode ++ tail) = some (values, tail) := by
  induction values with
  | nil => rfl
  | cons value rest ih => simp [readItems, List.flatMap_cons, List.append_assoc, roundtrip, ih]

private def readVector (read : List Nat → Option (α × List Nat))
    (bytes : List Nat) : Option (Nat × List α × List Nat) := do
  let (count, rest) ← readUnsigned bytes
  let (values, tail) ← readItems read count rest
  return (count, values, tail)

private theorem readVector_encode (encode : α → List Nat) (read : List Nat → Option (α × List Nat))
    (roundtrip : ∀ value tail, read (encode value ++ tail) = some (value, tail))
    (values : List α) :
    readVector read (encodeVector encode values) = some (values.length, values, []) := by
  have items := readItems_append encode read roundtrip values []
  rw [List.append_nil] at items
  simp [readVector, encodeVector, readUnsigned_append, items]

theorem exports_without_memory (entries : List Export) :
    readVector readExport (encodeExports entries none) = some (entries.length, entries, []) := by
  simpa [encodeExports, exportEntries] using readVector_encode encodeExport readExport readExport_append entries

theorem exports_with_memory (entries : List Export) (memoryName : List Nat) :
    readVector readExport (encodeExports entries (some memoryName)) =
      some (entries.length + 1, entries ++ [⟨memoryName, 2, 0⟩], []) := by
  have result := readVector_encode encodeExport readExport readExport_append
    (entries ++ [⟨memoryName, 2, 0⟩])
  rw [List.length_append] at result
  simpa [encodeExports, exportEntries] using result

private def readElements (bytes : List Nat) : Option (Nat × List Nat × List Nat) :=
  match bytes with
  | 1 :: 0 :: 0x41 :: 0x00 :: 0x0B :: rest => readVector readUnsigned rest
  | _ => none

theorem elements_empty : encodeElements [] = none := rfl

theorem elements_nonempty (index : Nat) (rest : List Nat) :
    (encodeElements (index :: rest)).bind readElements =
      some (rest.length + 1, index :: rest, []) := by
  simpa [encodeElements, tableZeroOffset, readElements] using
    readVector_encode encodeUnsigned readUnsigned readUnsigned_append (index :: rest)

end ParserProofs.WasmModuleSections
