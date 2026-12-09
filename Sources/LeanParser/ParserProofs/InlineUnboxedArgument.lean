import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.InlineUnboxedArgument

inductive Definition where
  | copy (source : UInt32)
  | call (callee : UInt32)

abbrev ReadDefinition := Nat → UInt32 → Option Definition

def latestDefinition (read : ReadDefinition) (value : UInt32) : Nat → Option Definition
  | 0 => none
  | index + 1 =>
    match read index value with
    | some definition => some definition
    | none => latestDefinition read value index

theorem latestDefinition_shadows (read : ReadDefinition) (value : UInt32) (index : Nat)
    (definition : Definition) (atIndex : read index value = some definition) :
    latestDefinition read value (index + 1) = some definition := by
  simp [latestDefinition, atIndex]

private def walk (read : ReadDefinition) (count : Nat) (unboxCallees : List UInt32)
    (value : UInt32) (visited : Std.HashSet UInt32) : Nat → Bool
  | 0 => false
  | fuel + 1 =>
    if visited.contains value then false
    else
      match latestDefinition read value count with
      | none => false
      | some (.copy source) => walk read count unboxCallees source (visited.insert value) fuel
      | some (.call callee) => unboxCallees.contains callee

def alreadyUnboxed (read : ReadDefinition) (count : Nat) (unboxCallees : List UInt32)
    (argument : UInt32) : Bool :=
  walk read count unboxCallees argument {} (count + 1)

theorem alreadyUnboxed_of_latest_call (read : ReadDefinition) (count : Nat)
    (unboxCallees : List UInt32) (argument callee : UInt32)
    (definition : latestDefinition read argument count = some (.call callee)) :
    alreadyUnboxed read count unboxCallees argument = unboxCallees.contains callee := by
  simp [alreadyUnboxed, walk, definition]

theorem alreadyUnboxed_of_self_copy (read : ReadDefinition) (count : Nat)
    (unboxCallees : List UInt32) (argument : UInt32)
    (definition : latestDefinition read argument count = some (.copy argument)) :
    alreadyUnboxed read count unboxCallees argument = false := by
  cases count <;> simp [alreadyUnboxed, walk, definition]

end ParserProofs.InlineUnboxedArgument
