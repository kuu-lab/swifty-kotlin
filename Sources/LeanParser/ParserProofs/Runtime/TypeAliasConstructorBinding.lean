import ParserProofs.TypeAliasConstructorBinding

namespace ParserProofs.Runtime.TypeAliasConstructorBinding

open ParserProofs.TypeAliasConstructorBinding

structure BindingInput where
  words : Array UInt64
  classCount : Nat
  ownerCount : Nat
  originalCount : Nat

structure BindingResult where
  valid : Bool
  routes : Array UInt64

/-
Input words: owner presence flags, original symbols, then specialized symbols.
Output pairs: original declaration index and a source index. Sources below
ownerCount select owner arguments; the remainder select specialized variables.
-/
-- @describe word
def run (input : BindingInput) : BindingResult := Id.run do
  let specializedStart := input.ownerCount + input.originalCount
  if specializedStart > input.words.size then return ⟨false, #[]⟩
  let ownerPresent := (input.words.extract 0 input.ownerCount).map (· != 0)
  let original := input.words.extract input.ownerCount specializedStart
  let specialized := input.words.extract specializedStart input.words.size
  let mut routes := #[]
  for step in plan input.classCount ownerPresent original specialized do
    let source := match step.source with
      | .owner index => index
      | .specialized index => input.ownerCount + index
    routes := routes.push step.destination.toUInt64 |>.push source.toUInt64
  return ⟨true, routes⟩

end ParserProofs.Runtime.TypeAliasConstructorBinding
