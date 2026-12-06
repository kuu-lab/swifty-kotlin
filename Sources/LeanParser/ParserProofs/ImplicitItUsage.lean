import ParserProofs.CoroutineReachability

/-!
Implicit-`it` usage in a serialized Kotlin expression graph.

The Swift encoder emits one row per expression. A row carries the expression
kind, lexical flags, and every expression child that the production analysis is
allowed to inspect. This module owns the traversal semantics: nodes whose
lexical scope shadows the outer implicit `it` are barriers, while all other
nodes expose their children to the reachability scan.

The root expression is encoded at node 0. That lets the implementation reuse
the proved finite-graph reachability worklist from `CoroutineReachability`.
-/

namespace ParserProofs.ImplicitItUsage

/-- Serialized expression kinds. The numeric values are part of the Swift/Lean
bridge contract. -/
def kindStringTemplate : Nat := 1
def kindNameRef : Nat := 2
def kindForExpr : Nat := 3
def kindWhileExpr : Nat := 4
def kindDoWhileExpr : Nat := 5
def kindLocalDecl : Nat := 6
def kindLocalAssign : Nat := 7
def kindMemberAssign : Nat := 8
def kindSafeMemberAssign : Nat := 9
def kindIndexedAssign : Nat := 10
def kindCall : Nat := 11
def kindMemberCall : Nat := 12
def kindIndexedAccess : Nat := 13
def kindBinary : Nat := 14
def kindWhenExpr : Nat := 15
def kindReturnExpr : Nat := 16
def kindIfExpr : Nat := 17
def kindTryExpr : Nat := 18
def kindUnaryExpr : Nat := 19
def kindIsCheck : Nat := 20
def kindAsCast : Nat := 21
def kindNullAssert : Nat := 22
def kindSafeMemberCall : Nat := 23
def kindCompoundAssign : Nat := 24
def kindIndexedCompoundAssign : Nat := 25
def kindMemberCompoundAssign : Nat := 26
def kindThrowExpr : Nat := 27
def kindLambdaLiteral : Nat := 28
def kindObjectLiteral : Nat := 29
def kindCallableRef : Nat := 30
def kindLocalFunDecl : Nat := 31
def kindLocalNominalDecl : Nat := 32
def kindBlockExpr : Nat := 33
def kindSuperRef : Nat := 34
def kindThisRef : Nat := 35
def kindInExpr : Nat := 36
def kindNotInExpr : Nat := 37
def kindDestructuringDecl : Nat := 38
def kindForDestructuringExpr : Nat := 39
def kindBreakExpr : Nat := 40
def kindContinueExpr : Nat := 41
def kindIntLiteral : Nat := 42
def kindLongLiteral : Nat := 43
def kindUIntLiteral : Nat := 44
def kindULongLiteral : Nat := 45
def kindFloatLiteral : Nat := 46
def kindDoubleLiteral : Nat := 47
def kindCharLiteral : Nat := 48
def kindNullLiteral : Nat := 49
def kindBoolLiteral : Nat := 50
def kindStringLiteral : Nat := 51
def kindMaximum : Nat := kindStringLiteral

/-- Bit 0: the node is a reference to the interned name `it`. -/
def flagItReference : Nat := 1
/-- Bit 1: a lambda has no explicit parameter list and therefore may introduce
the implicit `it` parameter. -/
def flagLambdaImplicitIt : Nat := 2
/-- Bit 2: a lambda explicitly declares a parameter named `it`. -/
def flagLambdaExplicitIt : Nat := 4

def hasFlag (flags bit : Nat) : Bool :=
  (flags / bit) % 2 == 1

structure Node where
  kind : Nat
  flags : Nat
  children : List Nat
deriving Repr, DecidableEq

abbrev Graph := Array Node

def isItReference (node : Node) : Bool :=
  node.kind == kindNameRef && hasFlag node.flags flagItReference

/-- A nested lambda shadows the outer implicit parameter when it can introduce
its own implicit `it`, or when an explicit parameter is itself named `it`. A
lambda whose explicit parameters have other names is transparent: an unqualified
`it` in its body still denotes the enclosing lambda's implicit parameter.
Local functions remain evaluation boundaries, matching the production analysis.
-/
def shadowsOuterImplicitIt (node : Node) : Bool :=
  node.kind == kindLocalFunDecl ||
    (node.kind == kindLambdaLiteral &&
      (hasFlag node.flags flagLambdaImplicitIt || hasFlag node.flags flagLambdaExplicitIt))

/-- Outgoing scan edges. Barrier nodes are present in the finite graph but have
no outgoing edges, so their bodies cannot satisfy the outer query. -/
def scanChildren (node : Node) : List Nat :=
  if shadowsOuterImplicitIt node then [] else node.children

/-- The finite graph consumed by the proved reachability worklist. -/
def scanGraph (nodes : Graph) : ParserProofs.CoroutineReachability.Graph :=
  nodes.map scanChildren

/-- True precisely when a node marked reachable from the root is an `it`
reference. -/
def usesImplicitIt (nodes : Graph) : Bool :=
  (ParserProofs.CoroutineReachability.blockOrder (scanGraph nodes)).any fun node =>
    node < nodes.size && isItReference (nodes[node]?.getD ⟨0, 0, []⟩)

theorem usesImplicitIt_iff_reachable (nodes : Graph) :
    usesImplicitIt nodes = true ↔
      ∃ node, ParserProofs.CoroutineReachability.Reachable (scanGraph nodes) node ∧
        node < nodes.size ∧ isItReference (nodes[node]?.getD ⟨0, 0, []⟩) := by
  simp [usesImplicitIt, List.any_eq_true, ParserProofs.CoroutineReachability.mem_blockOrder]

theorem shadowing_node_has_no_scan_children (node : Node)
    (shadows : shadowsOuterImplicitIt node = true) :
    scanChildren node = [] := by
  simp [scanChildren, shadows]

theorem transparent_node_preserves_children (node : Node)
    (transparent : shadowsOuterImplicitIt node = false) :
    scanChildren node = node.children := by
  simp [scanChildren, transparent]

theorem implicit_lambda_shadows_outer_it (flags : Nat)
    (implicitIt : hasFlag flags flagLambdaImplicitIt = true) :
    shadowsOuterImplicitIt ⟨kindLambdaLiteral, flags, []⟩ = true := by
  simp [shadowsOuterImplicitIt, implicitIt]

theorem explicit_it_lambda_shadows_outer_it (flags : Nat)
    (explicitIt : hasFlag flags flagLambdaExplicitIt = true) :
    shadowsOuterImplicitIt ⟨kindLambdaLiteral, flags, []⟩ = true := by
  simp [shadowsOuterImplicitIt, explicitIt]

theorem explicit_other_parameter_lambda_is_transparent :
    shadowsOuterImplicitIt ⟨kindLambdaLiteral, 0, []⟩ = false := by
  native_decide

/-- Shape validation for the wire format. Counts are exact where the AST node
has a fixed number of expression children and bounded where the production
analysis flattens a variable number of branches or elements. -/
def validChildCount (kind count : Nat) : Bool :=
  match kind with
  | 2 | 31 | 34 | 35 | 40 | 41 | 42 | 43 | 44 | 45 | 46 | 47 | 48 | 49 | 50 | 51 => count == 0
  | 7 | 19 | 20 | 21 | 22 | 24 | 27 | 28 | 38 => count == 1
  | 3 | 4 | 5 | 8 | 9 | 14 | 26 | 36 | 37 | 39 => count == 2
  | 6 | 16 | 30 => count == 0 || count == 1
  | 17 => count == 2 || count == 3
  | 10 | 11 | 12 | 13 | 23 | 25 => count >= 1
  | 1 | 15 | 18 | 29 | 32 | 33 => true
  | _ => false

end ParserProofs.ImplicitItUsage
