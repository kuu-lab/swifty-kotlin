namespace ParserProofs.StringTemplateLowering

inductive Step where
  | literal (index : Nat)
  | interpolate (index : Nat)
  | empty
  | useFirst
  | concatenate (right : Nat)
  deriving DecidableEq, Repr

def lowerParts (kinds : ByteArray) : Array Step := Id.run do
  let mut steps := #[]
  for index in [:kinds.size] do
    steps := steps.push (if kinds[index]! == 0 then .literal index else .interpolate index)
  return steps

def finish (count : Nat) : Array Step :=
  if count == 0 then #[.empty]
  else #[.useFirst] ++ (Array.range (count - 1)).map (fun index => .concatenate (index + 1))

def plan (kinds : ByteArray) : Array Step :=
  lowerParts kinds ++ finish kinds.size

inductive Conversion where
  | identity
  | nullableString
  | runtime
  deriving DecidableEq, Repr

def conversion (hasType exactString stringBase nullable : Bool) : Conversion :=
  if !hasType || exactString then .identity
  else if stringBase && nullable then .nullableString
  else .runtime

theorem empty_template : plan ⟨#[]⟩ = #[.empty] := by native_decide

theorem single_part_is_returned : plan ⟨#[1]⟩ = #[.interpolate 0, .useFirst] := by native_decide

theorem all_parts_are_lowered_before_left_associated_concatenation :
    plan ⟨#[0, 1, 1, 0]⟩ =
      #[.literal 0, .interpolate 1, .interpolate 2, .literal 3,
        .useFirst, .concatenate 1, .concatenate 2, .concatenate 3] := by native_decide

theorem absent_type_and_exact_string_are_identity :
    conversion false false false false = .identity ∧ conversion true true true false = .identity :=
  ⟨rfl, rfl⟩

theorem nullable_string_has_own_conversion :
    conversion true false true true = .nullableString ∧ conversion true false false true = .runtime :=
  ⟨rfl, rfl⟩

end ParserProofs.StringTemplateLowering
