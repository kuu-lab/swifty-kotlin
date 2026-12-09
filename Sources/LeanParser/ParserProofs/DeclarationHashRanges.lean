namespace ParserProofs.DeclarationHashRanges

structure Body where
  start : Int
  stop : Int
  isExpression : Bool

structure Declaration where
  start : Int
  stop : Int
  body : Option Body := none
  isScriptEntryPoint : Bool := false
  isInline : Bool := false
  hasReturnType : Bool := false

structure Span where
  start : Nat
  stop : Nat
  deriving BEq, Repr

structure Plan where
  whole : Span
  body : Span
  signaturePrefix : Span
  signatureSuffix : Span
  appendBodyToSignature : Bool
  deriving BEq, Repr

def span (length : Nat) (start stop : Int) : Span :=
  let lower := min start.toNat length
  ⟨lower, max lower (min stop.toNat length)⟩

def plan (length : Nat) (previousEnd : Int) (decl : Declaration) : Plan :=
  let gapStart := min previousEnd decl.start
  let whole := span length gapStart decl.stop
  let full : Plan := ⟨whole, whole, whole, span length decl.stop decl.stop, false⟩
  match decl.body with
  | none => full
  | some body =>
    if decl.isScriptEntryPoint || body.start < gapStart || decl.stop < body.stop then full
    else
      ⟨whole, span length body.start body.stop, span length gapStart body.start,
        span length body.stop decl.stop, decl.isInline || (body.isExpression && !decl.hasReturnType)⟩

def plans (length : Nat) (declarations : Array Declaration) : Array Plan := Id.run do
  let mut previousEnd : Int := 0
  let mut result := #[]
  for decl in declarations do
    result := result.push (plan length previousEnd decl)
    previousEnd := max previousEnd decl.stop
  return result

def Span.within (length : Nat) (s : Span) : Prop :=
  s.start ≤ s.stop ∧ s.stop ≤ length

theorem span_within (length : Nat) (start stop : Int) :
    (span length start stop).within length := by
  unfold span Span.within
  exact ⟨Nat.le_max_left .., Nat.max_le.mpr ⟨Nat.min_le_right .., Nat.min_le_right ..⟩⟩

theorem plan_within (length : Nat) (previousEnd : Int) (decl : Declaration) :
    let p := plan length previousEnd decl
    p.whole.within length ∧ p.body.within length ∧
      p.signaturePrefix.within length ∧ p.signatureSuffix.within length := by
  simp only [plan]
  split
  · exact ⟨span_within .., span_within .., span_within .., span_within ..⟩
  · split <;> exact ⟨span_within .., span_within .., span_within .., span_within ..⟩

end ParserProofs.DeclarationHashRanges
