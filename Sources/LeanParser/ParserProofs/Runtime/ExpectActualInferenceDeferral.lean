namespace ParserProofs.Runtime.ExpectActualInferenceDeferral

structure Input where
  kind : UInt8
  headerType : UInt32
  nullableAnyType : UInt32
  anyType : UInt32
  hasDeclaration : UInt8
  hasExplicitType : UInt8
  hasExpressionBody : UInt8

structure Result where
  shouldDefer : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let untyped := input.hasDeclaration = 1 ∧ input.hasExplicitType = 0
  ⟨if untyped ∧
       ((input.kind = 1 ∧ input.headerType = input.nullableAnyType) ∨
        (input.kind = 2 ∧ input.headerType = input.anyType ∧ input.hasExpressionBody = 1))
   then 1 else 0⟩

theorem property_iff (header nullableAny any : UInt32) (found explicit expr : UInt8) :
    (run ⟨1, header, nullableAny, any, found, explicit, expr⟩).shouldDefer = 1 ↔
      found = 1 ∧ explicit = 0 ∧ header = nullableAny := by
  simp [run, and_assoc]

theorem callable_iff (header nullableAny any : UInt32) (found explicit expr : UInt8) :
    (run ⟨2, header, nullableAny, any, found, explicit, expr⟩).shouldDefer = 1 ↔
      found = 1 ∧ explicit = 0 ∧ header = any ∧ expr = 1 := by
  simp [run, and_assoc]

theorem unrelated_kind_never_defers (input : Input) (property : input.kind ≠ 1)
    (callable : input.kind ≠ 2) : (run input).shouldDefer = 0 := by
  simp [run, property, callable]

end ParserProofs.Runtime.ExpectActualInferenceDeferral
