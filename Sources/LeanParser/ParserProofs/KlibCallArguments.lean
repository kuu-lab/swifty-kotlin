namespace ParserProofs.KlibCallArguments

inductive Representation where
  | current
  | pre240
  | legacy
  deriving DecidableEq

structure Layout where
  representation : Representation
  receiverCount : Nat
  deriving DecidableEq

def layout (currentCount pre240Count parameterCount : Nat) : Layout :=
  if currentCount ≠ 0 then ⟨.current, currentCount - parameterCount⟩
  else if pre240Count ≠ 0 then ⟨.pre240, pre240Count - parameterCount⟩
  else ⟨.legacy, 2⟩

inductive ValueAction where
  | supplied
  | useDefault
  | emptyVararg
  | missingParameter
  | missingRequired
  deriving DecidableEq

def valueAction (present : Bool) (parameter : Option (Bool × Bool)) : ValueAction :=
  if present then .supplied
  else match parameter with
    | none => .missingParameter
    | some (hasDefault, isVararg) =>
      if hasDefault then .useDefault else if isVararg then .emptyVararg else .missingRequired

theorem current_takes_precedence (h : currentCount ≠ 0) :
    layout currentCount pre240Count parameterCount = ⟨.current, currentCount - parameterCount⟩ := by
  simp [layout, h]

theorem pre240_takes_precedence_over_legacy (h : pre240Count ≠ 0) :
    layout 0 pre240Count parameterCount = ⟨.pre240, pre240Count - parameterCount⟩ := by
  simp [layout, h]

theorem current_receiver_count_is_bounded (h : currentCount ≠ 0) :
    (layout currentCount pre240Count parameterCount).receiverCount ≤ currentCount := by
  rw [current_takes_precedence h]
  exact Nat.sub_le _ _

theorem pre240_receiver_count_is_bounded (h : pre240Count ≠ 0) :
    (layout 0 pre240Count parameterCount).receiverCount ≤ pre240Count := by
  rw [pre240_takes_precedence_over_legacy h]
  exact Nat.sub_le _ _

theorem supplied_takes_precedence (parameter : Option (Bool × Bool)) :
    valueAction true parameter = .supplied := rfl

theorem default_takes_precedence_over_vararg (isVararg : Bool) :
    valueAction false (some (true, isVararg)) = .useDefault := rfl

end ParserProofs.KlibCallArguments
