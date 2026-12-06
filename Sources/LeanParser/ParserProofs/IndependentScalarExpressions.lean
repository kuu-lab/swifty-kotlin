set_option warningAsError true

namespace ParserProofs.IndependentScalarExpressions

inductive BodyKind where
  | unit
  | expr
  | block
  deriving Repr, DecidableEq, BEq

inductive ExpressionForm where
  | intLiteral
  | longLiteral
  | uintLiteral
  | ulongLiteral
  | floatLiteral
  | doubleLiteral
  | charLiteral
  | boolLiteral
  | stringLiteral
  | nameRef
  | localDecl
  | localAssign
  | returnExpr
  | blockExpr
  | unaryExpr
  | binary
  | ifExpr
  | unsupported
  deriving Repr, DecidableEq, BEq

structure ExpressionNode where
  form : ExpressionForm
  id : Nat
  name : Nat
  binaryOp : Nat
  delegated : Bool
  lateinit : Bool
  hasInitializer : Bool
  hasReturnLabel : Bool
  hasReturnValue : Bool
  deriving Repr, DecidableEq

structure FunctionFacts where
  hasDeclaredReturnType : Bool
  hasReceiverType : Bool
  contextReceiversEmpty : Bool
  typeParamsEmpty : Bool
  isInline : Bool
  isSuspend : Bool
  annotationsEmpty : Bool
  signaturePresent : Bool
  signatureTypeParametersEmpty : Bool
  signatureContextReceiversEmpty : Bool
  signatureReceiverAbsent : Bool
  returnTypeScalar : Bool
  parameterTypesScalar : List Bool
  varargFlags : List Bool
  defaultValueFlags : List Bool
  signatureValueParameterCount : Nat
  declaredValueParameterCount : Nat
  parameterNames : List Nat
  deriving Repr

structure Candidate where
  function : FunctionFacts
  body : BodyKind
  nodes : List ExpressionNode
  deriving Repr

def functionShape (facts : FunctionFacts) : Bool :=
  facts.hasDeclaredReturnType &&
  !facts.hasReceiverType &&
  facts.contextReceiversEmpty &&
  facts.typeParamsEmpty &&
  !facts.isInline &&
  !facts.isSuspend &&
  facts.annotationsEmpty &&
  facts.signaturePresent &&
  facts.signatureTypeParametersEmpty &&
  facts.signatureContextReceiversEmpty &&
  facts.signatureReceiverAbsent &&
  facts.returnTypeScalar &&
  facts.parameterTypesScalar.all id &&
  facts.varargFlags.all (fun value => !value) &&
  facts.defaultValueFlags.all (fun value => !value) &&
  facts.signatureValueParameterCount == facts.declaredValueParameterCount

def bodyPresent : BodyKind → Bool
  | .unit => false
  | .expr | .block => true

def validNode (node : ExpressionNode) : Bool :=
  match node.form with
  | .intLiteral | .longLiteral | .uintLiteral | .ulongLiteral | .floatLiteral
  | .doubleLiteral | .charLiteral | .boolLiteral | .stringLiteral => true
  | .nameRef | .localAssign | .blockExpr | .unaryExpr | .ifExpr => true
  | .localDecl => !node.delegated && !node.lateinit && node.hasInitializer
  | .returnExpr => !node.hasReturnLabel && node.hasReturnValue
  | .binary => decide (node.binaryOp < 15)
  | .unsupported => false

def referenceName? (node : ExpressionNode) : Option Nat :=
  match node.form with
  | .nameRef | .localAssign => some node.name
  | _ => none

def localDeclarationName? (node : ExpressionNode) : Option Nat :=
  match node.form with
  | .localDecl => some node.name
  | _ => none

def referencedNames (nodes : List ExpressionNode) : List Nat :=
  nodes.filterMap referenceName?

def localDeclarationNames (nodes : List ExpressionNode) : List Nat :=
  nodes.filterMap localDeclarationName?

def closedNames (parameterNames : List Nat) (nodes : List ExpressionNode) : List Nat :=
  parameterNames ++ localDeclarationNames nodes

def referenceClosure (parameterNames : List Nat) (nodes : List ExpressionNode) : Bool :=
  (referencedNames nodes).all fun name => (closedNames parameterNames nodes).contains name

def isReferenceNode (node : ExpressionNode) : Prop :=
  node.form = .nameRef ∨ node.form = .localAssign

def eligible (candidate : Candidate) : Bool :=
  functionShape candidate.function &&
  bodyPresent candidate.body &&
  candidate.nodes.all validNode &&
  referenceClosure candidate.function.parameterNames candidate.nodes

def selectedExpressions (candidate : Candidate) : List Nat :=
  if eligible candidate then candidate.nodes.map (·.id) else []

structure SelectionSpec (candidate : Candidate) : Prop where
  functionShape : ParserProofs.IndependentScalarExpressions.functionShape candidate.function = true
  bodyPresent : ParserProofs.IndependentScalarExpressions.bodyPresent candidate.body = true
  nodesSupported : ∀ node ∈ candidate.nodes, validNode node = true
  referencesClosed : ∀ name ∈ referencedNames candidate.nodes,
    name ∈ closedNames candidate.function.parameterNames candidate.nodes

theorem eligible_iff_spec (candidate : Candidate) :
    eligible candidate = true ↔ SelectionSpec candidate := by
  constructor
  · intro h
    simp [eligible] at h
    obtain ⟨⟨⟨hShape, hBody⟩, hNodes⟩, hClosure⟩ := h
    refine ⟨hShape, hBody, hNodes, ?_⟩
    · intro name present
      have allReferences : (referencedNames candidate.nodes).all
          (fun referenced => (closedNames candidate.function.parameterNames candidate.nodes).contains referenced) = true := by
        simpa [referenceClosure] using hClosure
      have contained := List.all_eq_true.mp allReferences name present
      rw [List.contains_eq_mem] at contained
      exact of_decide_eq_true contained
  · intro spec
    have nodesSupported : candidate.nodes.all validNode = true := by
      apply List.all_eq_true.mpr
      exact spec.nodesSupported
    have closure : referenceClosure candidate.function.parameterNames candidate.nodes = true := by
      unfold referenceClosure
      apply List.all_eq_true.mpr
      intro name present
      rw [List.contains_eq_mem]
      exact decide_eq_true_eq.mpr (spec.referencesClosed name present)
    simp [eligible, spec.functionShape, spec.bodyPresent, nodesSupported, closure]

theorem reference_node_mem_referencedNames
    (nodes : List ExpressionNode) (node : ExpressionNode)
    (present : node ∈ nodes) (reference : isReferenceNode node) :
    node.name ∈ referencedNames nodes := by
  apply List.mem_filterMap.mpr
  refine ⟨node, present, ?_⟩
  cases reference with
  | inl nameReference => simp [referenceName?, nameReference]
  | inr assignmentReference => simp [referenceName?, assignmentReference]

theorem eligible_reference_nodes_are_closed
    (candidate : Candidate) (node : ExpressionNode)
    (selected : eligible candidate = true) (present : node ∈ candidate.nodes)
    (reference : isReferenceNode node) :
    node.name ∈ closedNames candidate.function.parameterNames candidate.nodes := by
  have spec := (eligible_iff_spec candidate).mp selected
  exact spec.referencesClosed node.name
    (reference_node_mem_referencedNames candidate.nodes node present reference)

theorem selected_expressions_are_node_ids
    (candidate : Candidate) (selected : eligible candidate = true) :
    selectedExpressions candidate = candidate.nodes.map (·.id) := by
  simp [selectedExpressions, selected]

theorem ineligible_candidate_selects_no_expressions
    (candidate : Candidate) (rejected : eligible candidate = false) :
    selectedExpressions candidate = [] := by
  simp [selectedExpressions, rejected]

theorem unsupported_node_rejects_candidate
    (candidate : Candidate) (node : ExpressionNode)
    (present : node ∈ candidate.nodes) (unsupported : node.form = .unsupported) :
    eligible candidate = false := by
  by_cases selected : eligible candidate = true
  · have spec := (eligible_iff_spec candidate).mp selected
    have valid := spec.nodesSupported node present
    simp [validNode, unsupported] at valid
  · exact Bool.eq_false_iff.mpr selected

theorem binary_operator_boundary_instances :
    validNode ⟨.binary, 0, 0, 14, false, false, false, false, false⟩ = true ∧
    validNode ⟨.binary, 0, 0, 15, false, false, false, false, false⟩ = false := by
  native_decide

theorem local_decl_boundary_instances :
    validNode ⟨.localDecl, 0, 0, 0, false, false, true, false, false⟩ = true ∧
    validNode ⟨.localDecl, 0, 0, 0, true, false, true, false, false⟩ = false ∧
    validNode ⟨.localDecl, 0, 0, 0, false, true, true, false, false⟩ = false ∧
    validNode ⟨.localDecl, 0, 0, 0, false, false, false, false, false⟩ = false := by
  native_decide

end ParserProofs.IndependentScalarExpressions
