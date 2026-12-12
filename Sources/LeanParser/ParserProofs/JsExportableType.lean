set_option warningAsError true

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

def isExportable (bytes : List UInt8) (nodeCount edgeCount : Nat) : Bool :=
  if bytes.length != nodeCount * nodeWidth + edgeCount * edgeWidth then false
  else
    let nodes := parseNodesFrom bytes 0 nodeCount
    let edges := parseEdgesFrom bytes (nodeCount * nodeWidth) 0 edgeCount
    let results := evaluateNodes edges [] nodes
    nodeCount > 0 && results.getD (nodeCount - 1) false

theorem unit_depends_on_position_instance :
    nodeAccepted ⟨kindUnit, 1, 0, 0⟩ [] [] = true ∧
    nodeAccepted ⟨kindUnit, 0, 0, 0⟩ [] [] = false := by native_decide

theorem exported_array_and_class_children_are_recursive_instance :
    let stringNode : TypeNode := ⟨kindString, 0, 0, 0⟩
    let arrayNode : TypeNode := ⟨kindKotlinArray, 0, 0, 1⟩
    let exportedNode : TypeNode := ⟨kindExportedClass, 0, 1, 1⟩
    evaluateNodes [0, 1] [] [stringNode, arrayNode, exportedNode] = [true, true, true] := by native_decide

theorem unexported_star_and_function_input_unit_are_rejected_instance :
    nodeAccepted ⟨15, 0, 0, 0⟩ [] [] = false ∧
    nodeAccepted ⟨18, 0, 0, 0⟩ [] [] = false ∧
    evaluateNodes [0, 1] [] [⟨kindUnit, 0, 0, 0⟩, ⟨kindString, 0, 0, 0⟩, ⟨kindFunction, 0, 0, 2⟩] =
      [false, true, false] := by native_decide

theorem cycle_uses_current_rule_instance :
    nodeAccepted ⟨kindCycle, 0, 0, 0⟩ [] [] = true := by native_decide

end ParserProofs.JsExportableType
