/-
Record-shaped reified enumValues lowering scan for the generated typed binding.
-/
import ParserProofs.ReifiedEnumValuesLowering

namespace ParserProofs.Runtime.ReifiedEnumValuesLowering

open ParserProofs.ReifiedEnumValuesLowering

structure ScanInput where
  words : Array UInt64
  isInline : Bool

structure ScanResult where
  valid : Bool
  diagnostics : UInt64
  rows : Array UInt64

private def rowWidth : Nat := 12

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def boolAt (words : Array UInt64) (index : Nat) : Bool :=
  wordAt words index != 0

private def decodeCallee (raw : UInt64) : CalleeKind :=
  match raw with
  | 1 => .captureLoad
  | 2 => .pairFirst
  | _ => .other

private def decodeRow (words : Array UInt64) (offset : Nat) : InstructionFacts :=
  match wordAt words offset with
  | 1 =>
      .constInt (wordAt words (offset + 1)) (wordAt words (offset + 2))
  | 2 =>
      .constSymbol (wordAt words (offset + 1)) (boolAt words (offset + 11))
  | 3 =>
      .copy (wordAt words (offset + 1)) (wordAt words (offset + 2))
  | 4 =>
      .call {
        argument := wordAt words (offset + 1)
        result := wordAt words (offset + 2)
        callee := decodeCallee (wordAt words (offset + 3))
        argumentCount := (wordAt words (offset + 4)).toNat
        argumentPresent := boolAt words (offset + 5)
        resultPresent := boolAt words (offset + 6)
        symbolPresent := boolAt words (offset + 7)
        enumValuesIntrinsic := boolAt words (offset + 8)
        directLiteralPresent := boolAt words (offset + 9)
        directLiteralValue := wordAt words (offset + 10)
      }
  | _ => .other

private def decodeRows (words : Array UInt64) (count : Nat) : List InstructionFacts :=
  (List.range count).map fun index => decodeRow words (1 + index * rowWidth)

private def decodeTokens (words : Array UInt64) (start count : Nat) : List UInt64 :=
  (List.range count).map fun index => wordAt words (start + index)

private def actionCode : LoweringAction → UInt64
  | .passThrough => 0
  | .concreteEnum => 1
  | .runtimeToken => 2
  | .keepWithDiagnostic => 3
  | .keepWithoutDiagnostic => 4

private def encodeRows (rows : List ActionRow) : Array UInt64 :=
  rows.foldl (init := #[]) fun encoded row =>
    let withPresence := (encoded.push (actionCode row.action)).push
      (if row.token.isSome then 1 else 0)
    withPresence.push (row.token.getD 0)

/--
Input layout: `[instructionCount] + fixed twelve-word instruction rows +
[concreteTokenCount] + concrete token bit patterns`. Malformed input is
rejected explicitly so a truncated bridge buffer cannot become a partial
lowering plan.
-/
-- @describe word
def run (input : ScanInput) : ScanResult :=
  if input.words.size < 1 then
    ⟨false, 0, #[]⟩
  else
    let instructionCount := (wordAt input.words 0).toNat
    let tokenCountIndex := 1 + instructionCount * rowWidth
    if input.words.size < tokenCountIndex + 1 then
      ⟨false, 0, #[]⟩
    else
      let concreteCount := (wordAt input.words tokenCountIndex).toNat
      if input.words.size != tokenCountIndex + 1 + concreteCount then
        ⟨false, 0, #[]⟩
      else
        let instructions := decodeRows input.words instructionCount
        let concreteTokens := decodeTokens input.words (tokenCountIndex + 1) concreteCount
        let rows := scan instructions concreteTokens input.isInline
        ⟨true, UInt64.ofNat (diagnosticCount rows), encodeRows rows⟩

end ParserProofs.Runtime.ReifiedEnumValuesLowering
