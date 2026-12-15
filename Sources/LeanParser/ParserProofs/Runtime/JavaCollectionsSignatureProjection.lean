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

private def decodeMethod : UInt8 → Option ViewMethod
  | 1 => some .unmodifiableList
  | 2 => some .unmodifiableSet
  | 3 => some .unmodifiableMap
  | 4 => some .newSetFromMap
  | _ => none

private def decodePosition : UInt8 → Option Position
  | 0 => some .parameter
  | 1 => some .result
  | _ => none

private def decodeVariance : UInt8 → Option Variance
  | 0 => some .invariant
  | 1 => some .covariant
  | 2 => some .contravariant
  | _ => none

private def decodeKind : UInt8 → ArgumentKind
  | 1 => .typeParameter
  | 2 => .boolean
  | _ => .other

structure Input where
  method : UInt8
  position : UInt8
  variance : UInt8
  kind : UInt8

structure Result where
  platform : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  match decodeMethod input.method, decodePosition input.position, decodeVariance input.variance with
  | some method, some position, some variance =>
    ⟨(needsPlatformNullability method position variance (decodeKind input.kind)).toUInt8⟩
  | _, _, _ => ⟨0⟩

theorem unsupported_method (position variance kind : UInt8) :
    run ⟨0, position, variance, kind⟩ = ⟨0⟩ := by
  rfl

theorem star_projection (method position kind : UInt8) :
    run ⟨method, position, 3, kind⟩ = ⟨0⟩ := by
  cases hMethod : decodeMethod method <;> cases hPosition : decodePosition position <;> simp [run, hMethod, hPosition, decodeVariance]

end ParserProofs.Runtime.JavaCollectionsSignatureProjection
