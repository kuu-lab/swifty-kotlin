/-
Flat row contract for local nominal capture storage planning.
Input rows have ten words: hasInfo, kind, hasCapturedType, hasPropertyType,
elementIsUnit, mutable, delegated, contractInitialized, isFunctionType, lateinit.
Output rows have ten words: included, captureIndex, storage, boxesUnit, mutable,
deferred, attachFunctionType, attachDelegateSymbol, attachLateName, useCapturedType.
-/
import ParserProofs.JVMNominalCaptureStorage

namespace ParserProofs.Runtime.JVMNominalCaptureStorage

open ParserProofs.JVMNominalCaptureStorage

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  rows : Array UInt64

private def inputWidth : Nat := 10
private def outputWidth : Nat := 10

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def boolAt (words : Array UInt64) (index : Nat) : Bool :=
  wordAt words index == 1

private def isBoolWord (word : UInt64) : Bool :=
  word == 0 || word == 1

private def boolWord : Bool → UInt64
  | true => 1
  | false => 0

private def decodeKind (word : UInt64) : CaptureKind :=
  match word with
  | 0 => .local
  | 1 => .valueParameter
  | _ => .other

private def decodeRow (words : Array UInt64) (base : Nat) : CaptureFacts := {
  hasSymbolInfo := boolAt words (base + 0)
  kind := decodeKind (wordAt words (base + 1))
  hasCapturedLocalType := boolAt words (base + 2)
  hasPropertyType := boolAt words (base + 3)
  elementIsUnit := boolAt words (base + 4)
  mutable := boolAt words (base + 5)
  delegated := boolAt words (base + 6)
  contractInitialized := boolAt words (base + 7)
  semanticIsFunctionType := boolAt words (base + 8)
  lateinit := boolAt words (base + 9)
}

private def rowEncodingValid (words : Array UInt64) (base : Nat) : Bool :=
  isBoolWord (wordAt words (base + 0)) &&
  (wordAt words (base + 1)).toNat <= 2 &&
  isBoolWord (wordAt words (base + 2)) &&
  isBoolWord (wordAt words (base + 3)) &&
  isBoolWord (wordAt words (base + 4)) &&
  isBoolWord (wordAt words (base + 5)) &&
  isBoolWord (wordAt words (base + 6)) &&
  isBoolWord (wordAt words (base + 7)) &&
  isBoolWord (wordAt words (base + 8)) &&
  isBoolWord (wordAt words (base + 9))

private def storageCode : CaptureStorage → UInt64
  | .direct => 0
  | .delegatedObjectArray => 1
  | .elementArrayCell => 2

private def encodePlan (plan : CapturePlan) : Array UInt64 :=
  #[
    boolWord plan.included,
    UInt64.ofNat plan.captureIndex,
    storageCode plan.storage,
    boolWord plan.boxesUnit,
    boolWord plan.mutable,
    boolWord plan.deferredInitialization,
    boolWord plan.attachesFunctionType,
    boolWord plan.attachesDelegateSymbol,
    boolWord plan.attachesLateName,
    boolWord plan.usesCapturedLocalType
  ]

private def encodePlans (plans : List CapturePlan) : Array UInt64 := Id.run do
  let mut output := #[]
  for plan in plans do
    for word in encodePlan plan do
      output := output.push word
  return output

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let rowCount := words.size / inputWidth
  let shapeValid := words.size % inputWidth == 0
  let rowsValid := (List.range rowCount).all fun row =>
    rowEncodingValid words (row * inputWidth)
  let valid := shapeValid && rowsValid
  let candidates := (List.range rowCount).map fun row =>
    decodeRow words (row * inputWidth)
  let rows := if valid then encodePlans (layout candidates) else #[]
  ⟨if valid then 1 else 0, rows⟩

end ParserProofs.Runtime.JVMNominalCaptureStorage
