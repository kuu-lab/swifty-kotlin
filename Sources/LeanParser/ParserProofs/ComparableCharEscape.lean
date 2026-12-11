namespace ParserProofs.ComparableCharEscape

inductive UseKind where
  | value | statement | memberReceiver
  | equalOperand | notEqualOperand
  | lessThanOperand | lessOrEqualOperand | greaterThanOperand | greaterOrEqualOperand
  | otherBinaryOperand | typeSubject | whenSubject
  | copySource | assignmentValue | compoundAssignment
  deriving DecidableEq

structure Use where
  kind : UseKind
  depth : Nat := 0
  declarationDepth : Nat := 0
  namedCompareTo : Bool := false
  singleArgument : Bool := false
  candidateTarget : Bool := false
  charValue : Bool := false

inductive Decision where
  | ignore | box | copy
  deriving DecidableEq

def isCaptured (use : Use) : Bool :=
  use.depth > use.declarationDepth

def classify (use : Use) : Decision :=
  match use.kind with
  | .assignmentValue => if use.charValue then .ignore else .box
  | .copySource => if use.candidateTarget && !isCaptured use then .copy else .box
  | .value | .otherBinaryOperand | .compoundAssignment => .box
  | .memberReceiver =>
    if use.namedCompareTo && use.singleArgument && !isCaptured use then .ignore else .box
  | .statement | .equalOperand | .notEqualOperand | .lessThanOperand | .lessOrEqualOperand
  | .greaterThanOperand | .greaterOrEqualOperand | .typeSubject | .whenSubject =>
    if isCaptured use then .box else .ignore

theorem capturedReceiverBoxes (depth declarationDepth : Nat) (namedCompareTo singleArgument : Bool)
    (captured : declarationDepth < depth) :
    classify { kind := .memberReceiver, depth, declarationDepth, namedCompareTo, singleArgument } = .box := by
  simp [classify, isCaptured, captured]

theorem capturedStatementBoxes (depth declarationDepth : Nat) (captured : declarationDepth < depth) :
    classify { kind := .statement, depth, declarationDepth } = .box := by
  simp [classify, isCaptured, captured]

theorem copyIffNotCapturedAndCandidate (depth declarationDepth : Nat) (candidateTarget : Bool) :
    classify { kind := .copySource, depth, declarationDepth, candidateTarget } = .copy ↔
      depth ≤ declarationDepth ∧ candidateTarget = true := by
  cases candidateTarget <;> simp [classify, isCaptured, Nat.not_lt]

end ParserProofs.ComparableCharEscape
