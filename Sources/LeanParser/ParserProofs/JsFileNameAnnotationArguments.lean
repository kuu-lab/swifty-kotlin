set_option warningAsError true

namespace ParserProofs.JsFileNameAnnotationArguments

inductive AnnotationKind where
  | fileName
  | experimentalMarker
  deriving DecidableEq

inductive ArgumentEvidence where
  | uninspected
  | string
  | nonStringConstant
  | nonStringLiteral
  | unresolved
  deriving DecidableEq

inductive Decision where
  | accepted
  | inspectArgument
  | fileNameArity
  | markerArity
  | typeMismatch
  | notConstant
  deriving DecidableEq

def decide (kind : AnnotationKind) (argumentCount : Nat) (evidence : ArgumentEvidence) : Decision :=
  match kind, argumentCount with
  | .experimentalMarker, 0 => .accepted
  | .experimentalMarker, _ + 1 => .markerArity
  | .fileName, 1 =>
    match evidence with
    | .uninspected => .inspectArgument
    | .string => .accepted
    | .nonStringConstant | .nonStringLiteral => .typeMismatch
    | .unresolved => .notConstant
  | .fileName, _ => .fileNameArity

theorem marker_ignores_argument_evidence (count : Nat) (evidence : ArgumentEvidence) :
    decide .experimentalMarker count evidence = if count = 0 then .accepted else .markerArity := by
  cases count <;> rfl

theorem file_name_rejects_other_arities (count : Nat) (evidence : ArgumentEvidence) (h : count ≠ 1) :
    decide .fileName count evidence = .fileNameArity := by
  cases count with
  | zero => rfl
  | succ count =>
    cases count with
    | zero => exact False.elim (h rfl)
    | succ _ => rfl

theorem inspection_requires_one_file_name_argument (kind : AnnotationKind) (count : Nat)
    (evidence : ArgumentEvidence) :
    decide kind count evidence = .inspectArgument ↔
      kind = .fileName ∧ count = 1 ∧ evidence = .uninspected := by
  cases kind <;> cases count with
  | zero => simp [decide]
  | succ count => cases count <;> cases evidence <;> simp [decide]

end ParserProofs.JsFileNameAnnotationArguments
