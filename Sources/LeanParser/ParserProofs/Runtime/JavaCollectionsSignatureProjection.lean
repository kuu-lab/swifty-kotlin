namespace ParserProofs.Runtime.JavaCollectionsSignatureProjection

inductive ViewMethod where
  | unmodifiableList
  | unmodifiableSet
  | unmodifiableMap
  | newSetFromMap
  deriving DecidableEq

inductive Position where
  | parameter
  | result
  deriving DecidableEq

inductive Variance where
  | invariant
  | covariant
  | contravariant
  deriving DecidableEq

inductive ArgumentKind where
  | typeParameter
  | boolean
  | other
  deriving DecidableEq

def needsPlatformNullability (method : ViewMethod) (position : Position)
    (variance : Variance) (kind : ArgumentKind) : Bool :=
  (kind == .typeParameter && (variance == .invariant ||
    (position == .parameter && variance == .covariant))) ||
  (method == .newSetFromMap && position == .parameter &&
    variance == .covariant && kind == .boolean)

theorem parameter_rule (method : ViewMethod) (variance : Variance) (kind : ArgumentKind) :
    needsPlatformNullability method .parameter variance kind = true ↔
      (kind = .typeParameter ∧ (variance = .invariant ∨ variance = .covariant)) ∨
      (method = .newSetFromMap ∧ variance = .covariant ∧ kind = .boolean) := by
  cases method <;> cases variance <;> cases kind <;> decide

theorem result_rule (method : ViewMethod) (variance : Variance) (kind : ArgumentKind) :
    needsPlatformNullability method .result variance kind = true ↔
      variance = .invariant ∧ kind = .typeParameter := by
  cases method <;> cases variance <;> cases kind <;> decide

structure Input where
  method : Option ViewMethod
  position : Option Position
  variance : Option Variance
  kind : ArgumentKind

structure Result where
  platform : Bool

-- @describe scalar
def run (input : Input) : Result :=
  match input.method, input.position, input.variance with
  | some method, some position, some variance =>
    ⟨needsPlatformNullability method position variance input.kind⟩
  | _, _, _ => ⟨false⟩

theorem unsupported_method (position : Option Position) (variance : Option Variance) (kind : ArgumentKind) :
    run ⟨none, position, variance, kind⟩ = ⟨false⟩ := by
  rfl

theorem star_projection (method : Option ViewMethod) (position : Option Position) (kind : ArgumentKind) :
    run ⟨method, position, none, kind⟩ = ⟨false⟩ := by
  cases method <;> cases position <;> rfl

end ParserProofs.Runtime.JavaCollectionsSignatureProjection
