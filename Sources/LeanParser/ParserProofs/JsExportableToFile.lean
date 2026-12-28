set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.JsExportableType

structure TypeNode where
  kind : Nat
  allowUnit : Nat
  childStart : Nat
  childCount : Nat
  deriving Repr, DecidableEq

def nodeWidth : Nat := 8
def edgeWidth : Nat := 2

def uint16 (lo hi : UInt8) : Nat := lo.toNat + hi.toNat * 256

def parseNode (bytes : List UInt8) (offset : Nat) : TypeNode :=
  let byteAt n := (bytes.drop (offset + n)).headD 0
  ⟨(byteAt 0).toNat, (byteAt 1).toNat,
    uint16 (byteAt 2) (byteAt 3), uint16 (byteAt 4) (byteAt 5)⟩

def parseNodesFrom (bytes : List UInt8) (index : Nat) : Nat → List TypeNode
  | 0 => []
  | fuel + 1 =>
    parseNode bytes (index * nodeWidth) :: parseNodesFrom bytes (index + 1) fuel

def parseEdge (bytes : List UInt8) (offset : Nat) : Nat :=
  let byteAt n := (bytes.drop (offset + n)).headD 0
  uint16 (byteAt 0) (byteAt 1)

def parseEdgesFrom (bytes : List UInt8) (base : Nat) (index : Nat) : Nat → List Nat
  | 0 => []
  | fuel + 1 =>
    parseEdge bytes (base + index * edgeWidth) :: parseEdgesFrom bytes base (index + 1) fuel

def kindUnit : Nat := 0
def kindAny : Nat := 7
def kindString : Nat := 8
def kindTypeParam : Nat := 9
def kindExportablePrimitive : Nat := 10
def kindPrimitiveArray : Nat := 12
def kindKotlinArray : Nat := 13
def kindExportedClass : Nat := 14
def kindFunction : Nat := 16
def kindCycle : Nat := 17

def childrenPass (results : List Bool) (edges : List Nat) (start count : Nat) : Bool :=
  (List.range count).all fun offset =>
    let childIndex := edges.getD (start + offset) 65535
    results.getD childIndex false

def nodeAccepted (node : TypeNode) (results : List Bool) (edges : List Nat) : Bool :=
  if node.kind == kindUnit then node.allowUnit != 0
  else if node.kind == kindAny || node.kind == kindString || node.kind == kindTypeParam then true
  else if node.kind == kindExportablePrimitive || node.kind == kindPrimitiveArray then true
  else if node.kind == kindKotlinArray || node.kind == kindExportedClass || node.kind == kindFunction then
    childrenPass results edges node.childStart node.childCount
  else if node.kind == kindCycle then true
  else false

def evaluateNodes (edges : List Nat) (results : List Bool) : List TypeNode → List Bool
  | [] => results
  | node :: rest =>
    evaluateNodes edges (results ++ [nodeAccepted node results edges]) rest

private def childrenPassFast (results : Array Bool) (edges : Array Nat) (start count : Nat) : Bool :=
  (List.range count).all fun offset =>
    let childIndex := edges.getD (start + offset) 65535
    results.getD childIndex false

private def nodeAcceptedFast (node : TypeNode) (results : Array Bool) (edges : Array Nat) : Bool :=
  if node.kind == kindUnit then node.allowUnit != 0
  else if node.kind == kindAny || node.kind == kindString || node.kind == kindTypeParam then true
  else if node.kind == kindExportablePrimitive || node.kind == kindPrimitiveArray then true
  else if node.kind == kindKotlinArray || node.kind == kindExportedClass || node.kind == kindFunction then
    childrenPassFast results edges node.childStart node.childCount
  else if node.kind == kindCycle then true
  else false

private def evaluateNodesFastGo (edges : Array Nat) (results : Array Bool) :
    List TypeNode → Array Bool
  | [] => results
  | node :: rest =>
    evaluateNodesFastGo edges (results.push (nodeAcceptedFast node results edges)) rest

private def evaluateNodesFast (edges : List Nat) (results : List Bool) (nodes : List TypeNode) :
    List Bool :=
  (evaluateNodesFastGo edges.toArray results.toArray nodes).toList

private theorem nodeAcceptedFast_eq (node : TypeNode) (results : Array Bool) (edges : Array Nat) :
    nodeAcceptedFast node results edges = nodeAccepted node results.toList edges.toList := by
  simp [nodeAcceptedFast, nodeAccepted, childrenPassFast, childrenPass]

private theorem evaluateNodesFastGo_eq (edges : Array Nat) (results : Array Bool)
    (nodes : List TypeNode) :
    (evaluateNodesFastGo edges results nodes).toList =
      evaluateNodes edges.toList results.toList nodes := by
  induction nodes generalizing results with
  | nil => rfl
  | cons node rest ih =>
    simp only [evaluateNodesFastGo, evaluateNodes]
    rw [ih, nodeAcceptedFast_eq, Array.toList_push]

@[csimp] private theorem evaluateNodes_eq_fast : @evaluateNodes = @evaluateNodesFast := by
  funext edges results nodes
  symm
  simpa [evaluateNodesFast] using evaluateNodesFastGo_eq edges.toArray results.toArray nodes

def isExportable (bytes : List UInt8) (nodeCount edgeCount : Nat) : Bool :=
  if bytes.length != nodeCount * nodeWidth + edgeCount * edgeWidth then false
  else
    let nodes := parseNodesFrom bytes 0 nodeCount
    let edges := parseEdgesFrom bytes (nodeCount * nodeWidth) 0 edgeCount
    let results := evaluateNodesFastGo edges.toArray #[] nodes
    nodeCount > 0 && results.getD (nodeCount - 1) false

theorem unit_depends_on_position
    (allowUnit childStart childCount : Nat) (results : List Bool) (edges : List Nat) :
    nodeAccepted ⟨kindUnit, allowUnit, childStart, childCount⟩ results edges = (allowUnit != 0) := by
  simp [nodeAccepted, kindUnit]

theorem childrenPass_eq_true_iff
    (results : List Bool) (edges : List Nat) (start count : Nat) :
    childrenPass results edges start count = true ↔
      ∀ offset < count, results.getD (edges.getD (start + offset) 65535) false = true := by
  simp [childrenPass, List.all_eq_true]

theorem exported_array_and_class_children_are_recursive
    (node : TypeNode) (results : List Bool) (edges : List Nat)
    (hKind : node.kind = kindKotlinArray ∨ node.kind = kindExportedClass ∨ node.kind = kindFunction) :
    nodeAccepted node results edges = childrenPass results edges node.childStart node.childCount := by
  rcases hKind with h | h | h <;>
    simp [nodeAccepted, h, kindUnit, kindAny, kindString, kindTypeParam,
      kindExportablePrimitive, kindPrimitiveArray, kindKotlinArray, kindExportedClass, kindFunction]

theorem failing_child_rejects_recursive_node
    (node : TypeNode) (results : List Bool) (edges : List Nat) (offset : Nat)
    (hKind : node.kind = kindKotlinArray ∨ node.kind = kindExportedClass ∨ node.kind = kindFunction)
    (hOffset : offset < node.childCount)
    (hFail : results.getD (edges.getD (node.childStart + offset) 65535) false = false) :
    nodeAccepted node results edges = false := by
  rw [exported_array_and_class_children_are_recursive node results edges hKind]
  cases hPass : childrenPass results edges node.childStart node.childCount with
  | false => rfl
  | true =>
    have hAll := (childrenPass_eq_true_iff results edges node.childStart node.childCount).mp hPass
    have hTrue := hAll offset hOffset
    rw [hFail] at hTrue
    contradiction

theorem unknown_kind_is_rejected
    (node : TypeNode) (results : List Bool) (edges : List Nat)
    (hUnit : node.kind ≠ kindUnit)
    (hAny : node.kind ≠ kindAny)
    (hString : node.kind ≠ kindString)
    (hTypeParam : node.kind ≠ kindTypeParam)
    (hPrim : node.kind ≠ kindExportablePrimitive)
    (hPrimArr : node.kind ≠ kindPrimitiveArray)
    (hKtArr : node.kind ≠ kindKotlinArray)
    (hExported : node.kind ≠ kindExportedClass)
    (hFun : node.kind ≠ kindFunction)
    (hCycle : node.kind ≠ kindCycle) :
    nodeAccepted node results edges = false := by
  simp [nodeAccepted, hUnit, hAny, hString, hTypeParam, hPrim, hPrimArr, hKtArr, hExported, hFun, hCycle]

theorem cycle_uses_current_rule
    (allowUnit childStart childCount : Nat) (results : List Bool) (edges : List Nat) :
    nodeAccepted ⟨kindCycle, allowUnit, childStart, childCount⟩ results edges = true := by
  simp [nodeAccepted, kindUnit, kindAny, kindString, kindTypeParam,
    kindExportablePrimitive, kindPrimitiveArray, kindKotlinArray, kindExportedClass,
    kindFunction, kindCycle]

theorem isExportable_rejects_length_mismatch
    (bytes : List UInt8) (nodeCount edgeCount : Nat)
    (hLen : bytes.length ≠ nodeCount * nodeWidth + edgeCount * edgeWidth) :
    isExportable bytes nodeCount edgeCount = false := by
  simp [isExportable, hLen]

end ParserProofs.JsExportableType
end

section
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
end
