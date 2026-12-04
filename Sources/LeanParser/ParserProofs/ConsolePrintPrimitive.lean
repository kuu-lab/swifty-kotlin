import ParserProofs.InlineExprAliasResolution

namespace ParserProofs.ConsolePrintPrimitive

inductive Primitive where
  | boolean | char | int | long | float | double | ulong | byte | short
  deriving DecidableEq

def runtimePrimitive : String → Option Primitive
  | "kk_box_bool" | "kk_unbox_bool" => some .boolean
  | "kk_box_char" | "kk_unbox_char" | "kk_char_sequence_get" => some .char
  | "kk_box_int" | "kk_unbox_int" => some .int
  | "kk_box_long" | "kk_box_long_nonnull" | "kk_unbox_long" => some .long
  | "kk_box_float" | "kk_unbox_float" => some .float
  | "kk_box_double" | "kk_box_double_nonnull" | "kk_unbox_double" => some .double
  | "kk_box_ulong" | "kk_box_ulong_nonnull" | "kk_unbox_ulong" => some .ulong
  | "kk_box_byte" => some .byte
  | "kk_box_short" => some .short
  | _ => none

inductive Producer where
  | copy (source : Nat)
  | call (callee : String)

private def inferFromTable
    (steps : InlineExprAliasResolution.StepTable) (primitives : Array (Option Primitive))
    (start : Nat) : Option Primitive :=
  let endpoint := InlineExprAliasResolution.resolve steps start
  match InlineExprAliasResolution.successor steps endpoint with
  | some _ => none
  | none => primitives[endpoint]?.join

def infer (nodeCount start : Nat) (producers : Array (Nat × Producer)) : Option Primitive := Id.run do
  let mut steps := Array.replicate nodeCount nodeCount
  let mut primitives := Array.replicate nodeCount none
  for (result, producer) in producers do
    match producer with
    | .copy source =>
      steps := steps.setIfInBounds result source
      primitives := primitives.setIfInBounds result none
    | .call callee =>
      if let some primitive := runtimePrimitive callee then
        steps := steps.setIfInBounds result nodeCount
        primitives := primitives.setIfInBounds result (some primitive)
  return inferFromTable steps primitives start

private theorem inferFromTable_noPrimitiveAtCycle
    (steps : InlineExprAliasResolution.StepTable) (primitives : Array (Option Primitive))
    (start repeated : Nat) (bound : start < steps.size)
    (path : InlineExprAliasResolution.CleanCycle steps (fun _ => False) start repeated)
    (edge : (InlineExprAliasResolution.successor steps repeated).isSome = true) :
    inferFromTable steps primitives start = none := by
  unfold inferFromTable
  rw [InlineExprAliasResolution.resolve_follows_clean_cycle steps start repeated bound path]
  cases h : InlineExprAliasResolution.successor steps repeated with
  | none => simp [h] at edge
  | some _ => simp [h]

example : infer 3 0 #[(1, .call "kk_unbox_char"), (2, .call "kk_box_bool"),
    (0, .copy 2), (0, .copy 1), (1, .call "ordinary")] = some .char := by native_decide

example : infer 2 0 #[(0, .copy 1), (1, .call "kk_box_bool"),
    (0, .call "kk_box_long_nonnull")] = some .long := by native_decide

example : infer 2 0 #[(0, .call "kk_box_bool"), (0, .copy 1), (1, .copy 0)] = none := by
  native_decide

end ParserProofs.ConsolePrintPrimitive
