import ParserProofs.TypeAliasConstructorPlan

namespace ParserProofs.Runtime.TypeAliasConstructorPlanFFI

open ParserProofs.TypeAliasConstructorPlan

@[extern "kswiftk_lean_word_plan_read_input"]
private opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
private opaque writeWord (context : USize) (index value : UInt64) : IO Unit

private def noTarget : UInt64 := 0xffffffffffffffff

private def decodeArgument (word : UInt64) : OwnerArgument :=
  if word == noTarget then .star
  else if word == noTarget - 1 then .concrete
  else .parameter word.toUInt32

/-
Input: [class count, parameter count, owner count, alias count], then owner argument words,
alias symbol words, and reified indices. Owner words are UInt32 symbol IDs, UInt64.max for
stars, or UInt64.max - 1 for concrete types.
Output: [0] on rejection, or [1, constructor count], then one bound target per owner
argument (UInt64.max for none), constructor source indices, and remapped reified indices.
-/
@[export kswiftk_lean_type_alias_constructor_plan_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount < 4 then return noTarget
  let classCount := (readWord context 0).toNat
  let parameterCount := (readWord context 1).toNat
  let ownerCount := (readWord context 2).toNat
  let aliasCount := (readWord context 3).toNat
  let reifiedStart := 4 + ownerCount + aliasCount
  if reifiedStart > inputCount.toNat then return noTarget
  let ownerArguments := (Array.range' 4 ownerCount).map
    fun index => decodeArgument (readWord context index.toUInt64)
  let aliasSymbols := (Array.range' (4 + ownerCount) aliasCount).map
    fun index => (readWord context index.toUInt64).toUInt32
  let reified := (Array.range' reifiedStart (inputCount.toNat - reifiedStart)).map
    fun index => (readWord context index.toUInt64).toNat
  let words : Array UInt64 := match specialize classCount parameterCount aliasSymbols ownerArguments reified with
    | none => #[0]
    | some plan => #[1, plan.constructorIndices.size.toUInt64] ++
      plan.aliasBoundTargets.map (fun target => (target.map Nat.toUInt64).getD noTarget) ++
      plan.constructorIndices.map Nat.toUInt64 ++ plan.reifiedIndices.map Nat.toUInt64
  let mut index : UInt64 := 0
  for word in words do
    writeWord context index word
    index := index + 1
  return words.size.toUInt64

end ParserProofs.Runtime.TypeAliasConstructorPlanFFI
