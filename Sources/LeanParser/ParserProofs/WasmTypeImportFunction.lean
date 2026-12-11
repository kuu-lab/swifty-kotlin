import ParserProofs.LEB128

namespace ParserProofs.WasmTypeImportFunction

open LEB128 (encodeUnsigned)

structure FunctionType where
  params : List Nat
  results : List Nat

structure FunctionImport where
  moduleName : List Nat
  fieldName : List Nat
  typeIndex : Nat

def encodeVector (encode : α → List Nat) (items : List α) : List Nat :=
  encodeUnsigned items.length ++ items.flatMap encode

def encodeBytes : List Nat → List Nat := encodeVector fun byte => [byte]

def encodeType (type : FunctionType) : List Nat :=
  0x60 :: (encodeBytes type.params ++ encodeBytes type.results)

def encodeImport (entry : FunctionImport) : List Nat :=
  encodeBytes entry.moduleName ++ encodeBytes entry.fieldName ++ [0] ++ encodeUnsigned entry.typeIndex

def encodeTypes : List FunctionType → List Nat := encodeVector encodeType

def encodeImports : List FunctionImport → List Nat := encodeVector encodeImport

def encodeFunctions : List Nat → List Nat := encodeVector encodeUnsigned

private def readUnsigned : List Nat → Option (Nat × List Nat)
  | [] => none
  | byte :: bytes => do
    if byte < 128 then
      some (byte, bytes)
    else
      let (rest, tail) ← readUnsigned bytes
      some (byte % 128 + 128 * rest, tail)

private theorem readUnsigned_append (value : Nat) (tail : List Nat) :
    readUnsigned (encodeUnsigned value ++ tail) = some (value, tail) := by
  induction value using LEB128.encodeUnsigned.induct with
  | case1 n copy small =>
    change n < 128 at small
    rw [LEB128.encodeUnsigned.eq_1, ite_eq_left small]
    simp [readUnsigned, small]
  | case2 n copy large ih =>
    change ¬ n < 128 at large
    change readUnsigned (encodeUnsigned (n / 128) ++ tail) = some (n / 128, tail) at ih
    rw [LEB128.encodeUnsigned.eq_1, ite_eq_right large]
    simp [readUnsigned, show ¬ n % 128 + 128 < 128 by omega, ih]
    omega

private def readItems (read : List Nat → Option (α × List Nat)) :
    Nat → List Nat → Option (List α × List Nat)
  | 0, bytes => some ([], bytes)
  | count + 1, bytes => do
    let (item, next) ← read bytes
    let (items, tail) ← readItems read count next
    some (item :: items, tail)

private def readVector (read : List Nat → Option (α × List Nat))
    (bytes : List Nat) : Option (List α × List Nat) := do
  let (count, rest) ← readUnsigned bytes
  readItems read count rest

private theorem readItems_append (encode : α → List Nat)
    (read : List Nat → Option (α × List Nat))
    (step : ∀ item tail, read (encode item ++ tail) = some (item, tail))
    (items : List α) (tail : List Nat) :
    readItems read items.length (items.flatMap encode ++ tail) = some (items, tail) := by
  induction items with
  | nil => rfl
  | cons head rest ih =>
    simp [readItems, List.append_assoc, step, ih]

private theorem readVector_append (encode : α → List Nat)
    (read : List Nat → Option (α × List Nat))
    (step : ∀ item tail, read (encode item ++ tail) = some (item, tail))
    (items : List α) (tail : List Nat) :
    readVector read (encodeVector encode items ++ tail) = some (items, tail) := by
  simp [readVector, encodeVector, List.append_assoc, readUnsigned_append, readItems_append, step]

private def readByte : List Nat → Option (Nat × List Nat)
  | [] => none
  | byte :: tail => some (byte, tail)

private def readBytes : List Nat → Option (List Nat × List Nat) := readVector readByte

private theorem readBytes_append (bytes tail : List Nat) :
    readBytes (encodeBytes bytes ++ tail) = some (bytes, tail) :=
  readVector_append _ readByte (by intros; rfl) bytes tail

private def readType : List Nat → Option (FunctionType × List Nat)
  | 0x60 :: bytes => do
    let (params, rest) ← readBytes bytes
    let (results, tail) ← readBytes rest
    some (⟨params, results⟩, tail)
  | _ => none

private theorem readType_append (type : FunctionType) (tail : List Nat) :
    readType (encodeType type ++ tail) = some (type, tail) := by
  cases type
  simp [encodeType, readType, List.append_assoc, readBytes_append]

private def readImport (bytes : List Nat) : Option (FunctionImport × List Nat) := do
  let (moduleName, rest) ← readBytes bytes
  let (fieldName, desc) ← readBytes rest
  let 0 :: indexBytes := desc | none
  let (typeIndex, tail) ← readUnsigned indexBytes
  some (⟨moduleName, fieldName, typeIndex⟩, tail)

private theorem readImport_append (entry : FunctionImport) (tail : List Nat) :
    readImport (encodeImport entry ++ tail) = some (entry, tail) := by
  cases entry
  simp [encodeImport, readImport, List.append_assoc, readBytes_append, readUnsigned_append]

theorem types_roundtrip (types : List FunctionType) (tail : List Nat) :
    readVector readType (encodeTypes types ++ tail) = some (types, tail) :=
  readVector_append _ _ readType_append types tail

theorem imports_roundtrip (imports : List FunctionImport) (tail : List Nat) :
    readVector readImport (encodeImports imports ++ tail) = some (imports, tail) :=
  readVector_append _ _ readImport_append imports tail

theorem functions_roundtrip (indices : List Nat) (tail : List Nat) :
    readVector readUnsigned (encodeFunctions indices ++ tail) = some (indices, tail) :=
  readVector_append _ _ readUnsigned_append indices tail

end ParserProofs.WasmTypeImportFunction
