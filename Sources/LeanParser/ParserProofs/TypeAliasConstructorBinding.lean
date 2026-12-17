import Std.Data.HashMap

namespace ParserProofs.TypeAliasConstructorBinding

inductive Source where
  | owner (index : Nat)
  | specialized (index : Nat)
  deriving DecidableEq, Repr

structure Step where
  destination : Nat
  source : Source
  deriving DecidableEq, Repr

def ownerStep (present : Bool) (index : Nat) : Option Step :=
  if present then some ⟨index, .owner index⟩ else none

def constructorStep (classCount : Nat) (specializedSlots : Std.HashMap UInt64 Nat)
    (index : Nat) (symbol : UInt64) : Option Step :=
  if index < classCount then none
  else (specializedSlots[symbol]?).map fun source => ⟨index, .specialized source⟩

def plan (classCount : Nat) (ownerPresent : Array Bool)
    (original specialized : Array UInt64) : Array Step :=
  let specializedSlots := (Array.range specialized.size).foldl
    (fun slots index => slots.insert (specialized.getD index 0) index)
    ({} : Std.HashMap UInt64 Nat)
  let ownerSteps := (Array.range (min ownerPresent.size original.size)).filterMap
    fun index => ownerStep (ownerPresent.getD index false) index
  let constructorSteps := (Array.range original.size).filterMap
    fun index => constructorStep classCount specializedSlots index (original.getD index 0)
  ownerSteps ++ constructorSteps

theorem starHasNoBinding (index : Nat) :
    ownerStep false index = none := rfl

theorem ownerParameterIsNotForwarded (classCount index : Nat)
    (slots : Std.HashMap UInt64 Nat) (symbol : UInt64) (owner : index < classCount) :
    constructorStep classCount slots index symbol = none := by
  simp [constructorStep, owner]

end ParserProofs.TypeAliasConstructorBinding
