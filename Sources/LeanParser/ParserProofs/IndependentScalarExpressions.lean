import Std.Data.HashSet.Lemmas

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
  children : List Nat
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
  rootIndexes : List Nat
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

def totalChildCount (nodes : List ExpressionNode) : Nat :=
  (nodes.map fun node => node.children.length).sum

def traversalFuel (nodes : List ExpressionNode) (roots : List Nat) : Nat :=
  roots.length + totalChildCount nodes + 1

-- Depth-first graph traversal with explicit duplicate suppression. The fuel
-- bounds every initial root or child edge that can ever be pushed onto the
-- worklist, so cyclic serialized graphs cannot make the scan diverge.
private def traverseFast (nodes : Array ExpressionNode) :
    Nat → List Nat → Std.HashSet Nat → List Nat → List Nat
  | 0, _, _, acc => acc.reverse
  | _ + 1, [], _, acc => acc.reverse
  | fuel + 1, index :: rest, visited, acc =>
    if visited.contains index then
      traverseFast nodes fuel rest visited acc
    else
      match nodes[index]? with
      | none => traverseFast nodes fuel rest visited acc
      | some node => traverseFast nodes fuel (node.children ++ rest) (visited.insert index) (index :: acc)

def rawReachableIndexes (nodes : List ExpressionNode) (roots : List Nat) : List Nat :=
  traverseFast nodes.toArray (traversalFuel nodes roots) roots {} []

-- Report nodes in serialization order while using only the Lean-computed
-- traversal result to decide membership.
def reachableIndexes (nodes : List ExpressionNode) (roots : List Nat) : List Nat :=
  let reached := Std.HashSet.ofList (rawReachableIndexes nodes roots)
  (List.range nodes.length).filter fun index => reached.contains index

def reachableNodes (nodes : List ExpressionNode) (roots : List Nat) : List ExpressionNode :=
  let reached := Std.HashSet.ofList (rawReachableIndexes nodes roots)
  nodes.zipIdx.filterMap (fun (node, index) =>
    if reached.contains index then some node else none)

def bodyNodes (candidate : Candidate) : List ExpressionNode :=
  reachableNodes candidate.nodes candidate.rootIndexes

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
  let closed := Std.HashSet.ofList (closedNames parameterNames nodes)
  (referencedNames nodes).all fun name => closed.contains name

def isReferenceNode (node : ExpressionNode) : Prop :=
  node.form = .nameRef ∨ node.form = .localAssign

def eligible (candidate : Candidate) : Bool :=
  let body := bodyNodes candidate
  functionShape candidate.function &&
  bodyPresent candidate.body &&
  body.all validNode &&
  referenceClosure candidate.function.parameterNames body

def selectedExpressions (candidate : Candidate) : List Nat :=
  if eligible candidate then (bodyNodes candidate).map (·.id) else []

structure SelectionSpec (candidate : Candidate) : Prop where
  functionShape : ParserProofs.IndependentScalarExpressions.functionShape candidate.function = true
  bodyPresent : ParserProofs.IndependentScalarExpressions.bodyPresent candidate.body = true
  nodesSupported : ∀ node ∈ bodyNodes candidate, validNode node = true
  referencesClosed : ∀ name ∈ referencedNames (bodyNodes candidate),
    name ∈ closedNames candidate.function.parameterNames (bodyNodes candidate)

theorem eligible_iff_spec (candidate : Candidate) :
    eligible candidate = true ↔ SelectionSpec candidate := by
  constructor
  · intro h
    simp [eligible] at h
    obtain ⟨⟨⟨hShape, hBody⟩, hNodes⟩, hClosure⟩ := h
    refine ⟨hShape, hBody, hNodes, ?_⟩
    · intro name present
      have allReferences : (referencedNames (bodyNodes candidate)).all
          (fun referenced => (closedNames candidate.function.parameterNames (bodyNodes candidate)).contains referenced) = true := by
        simpa [referenceClosure] using hClosure
      have contained := List.all_eq_true.mp allReferences name present
      rw [List.contains_eq_mem] at contained
      exact of_decide_eq_true contained
  · intro spec
    have nodesSupported : (bodyNodes candidate).all validNode = true := by
      apply List.all_eq_true.mpr
      exact spec.nodesSupported
    have closure : referenceClosure candidate.function.parameterNames (bodyNodes candidate) = true := by
      unfold referenceClosure
      apply List.all_eq_true.mpr
      intro name present
      rw [Std.HashSet.contains_ofList, List.contains_eq_mem]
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
    (selected : eligible candidate = true) (present : node ∈ bodyNodes candidate)
    (reference : isReferenceNode node) :
    node.name ∈ closedNames candidate.function.parameterNames (bodyNodes candidate) := by
  have spec := (eligible_iff_spec candidate).mp selected
  exact spec.referencesClosed node.name
    (reference_node_mem_referencedNames (bodyNodes candidate) node present reference)

theorem selected_expressions_are_reachable_node_ids
    (candidate : Candidate) (selected : eligible candidate = true) :
    selectedExpressions candidate = (bodyNodes candidate).map (·.id) := by
  simp [selectedExpressions, selected]

theorem ineligible_candidate_selects_no_expressions
    (candidate : Candidate) (rejected : eligible candidate = false) :
    selectedExpressions candidate = [] := by
  simp [selectedExpressions, rejected]

theorem unsupported_reachable_node_rejects_candidate
    (candidate : Candidate) (node : ExpressionNode)
    (present : node ∈ bodyNodes candidate) (unsupported : node.form = .unsupported) :
    eligible candidate = false := by
  by_cases selected : eligible candidate = true
  · have spec := (eligible_iff_spec candidate).mp selected
    have valid := spec.nodesSupported node present
    simp [validNode, unsupported] at valid
  · exact Bool.eq_false_iff.mpr selected

private def traversalProbeNodes : List ExpressionNode := [
  ⟨.intLiteral, 10, 0, 0, false, false, false, false, false, [1, 2]⟩,
  ⟨.intLiteral, 11, 0, 0, false, false, false, false, false, [2]⟩,
  ⟨.intLiteral, 12, 0, 0, false, false, false, false, false, []⟩
]

theorem traversal_closure_instances :
    rawReachableIndexes traversalProbeNodes [0] = [0, 1, 2] ∧
    rawReachableIndexes traversalProbeNodes [1] = [1, 2] ∧
    rawReachableIndexes traversalProbeNodes [2] = [2] ∧
    reachableIndexes traversalProbeNodes [0] = [0, 1, 2] := by
  simp [reachableIndexes, rawReachableIndexes, traversalFuel, totalChildCount, traverseFast, traversalProbeNodes]
  decide

theorem binary_operator_boundary_instances :
    validNode ⟨.binary, 0, 0, 14, false, false, false, false, false, []⟩ = true ∧
    validNode ⟨.binary, 0, 0, 15, false, false, false, false, false, []⟩ = false := by
  decide

theorem local_decl_boundary_instances :
    validNode ⟨.localDecl, 0, 0, 0, false, false, true, false, false, []⟩ = true ∧
    validNode ⟨.localDecl, 0, 0, 0, true, false, true, false, false, []⟩ = false ∧
    validNode ⟨.localDecl, 0, 0, 0, false, true, true, false, false, []⟩ = false ∧
    validNode ⟨.localDecl, 0, 0, 0, false, false, false, false, false, []⟩ = false := by
  decide

end ParserProofs.IndependentScalarExpressions
