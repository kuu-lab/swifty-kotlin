/-
Typed word-scan adapter for JVM sequence-builder name resolution. The wire
format is a count followed by fixed nine-word candidate rows; malformed rows
return status 2 instead of a valid negative answer.
-/
import ParserProofs.JVMSequenceBuilderResolution

namespace ParserProofs.Runtime.JVMSequenceBuilderResolution

structure Input where
  words : Array UInt64
  requiresResolvedLibraryCalls : Bool
  hasName : Bool
  localShadowed : Bool
  kotlin : UInt64
  sequences : UInt64
  sequenceName : UInt64
  iteratorName : UInt64

structure Result where
  status : UInt64
  name : UInt64

private def rowWidth : Nat := 9

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def boolAt (words : Array UInt64) (index : Nat) : Bool :=
  wordAt words index != 0

private def candidateAt (words : Array UInt64) (row : Nat) : ParserProofs.JVMSequenceBuilderResolution.Candidate :=
  let base := 1 + row * rowWidth
  { hasSymbol := boolAt words base
    isFunction := boolAt words (base + 1)
    isResidualStdlib := boolAt words (base + 2)
    isSynthetic := boolAt words (base + 3)
    name := (wordAt words (base + 4)).toNat
    fqNameCount := (wordAt words (base + 5)).toNat
    fqName0 := (wordAt words (base + 6)).toNat
    fqName1 := (wordAt words (base + 7)).toNat
    fqName2 := (wordAt words (base + 8)).toNat }

private def candidates (words : Array UInt64) (count : Nat) : List ParserProofs.JVMSequenceBuilderResolution.Candidate :=
  (List.range count).map (candidateAt words)

-- @describe word
def run (input : Input) : Result :=
  let count := (wordAt input.words 0).toNat
  if input.words.size != 1 + count * rowWidth then
    ⟨2, 0⟩
  else
    let env : ParserProofs.JVMSequenceBuilderResolution.Environment :=
      { requiresResolvedLibraryCalls := input.requiresResolvedLibraryCalls
        hasName := input.hasName
        localShadowed := input.localShadowed
        kotlin := input.kotlin.toNat
        sequences := input.sequences.toNat
        sequenceName := input.sequenceName.toNat
        iteratorName := input.iteratorName.toNat }
    match ParserProofs.JVMSequenceBuilderResolution.resolve env (candidates input.words count) with
    | some name => ⟨1, UInt64.ofNat name⟩
    | none => ⟨0, 0⟩

end ParserProofs.Runtime.JVMSequenceBuilderResolution
