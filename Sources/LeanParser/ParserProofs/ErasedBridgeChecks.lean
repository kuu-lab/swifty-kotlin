set_option warningAsError true

namespace ParserProofs.ErasedBridgeChecks

inductive TypeKind where
  | other | typeParam | primitive | classType | stringStruct | functionType | kClassType | nothing
  deriving Repr, DecidableEq

structure TypeNode where
  typeRaw : Nat
  kind : TypeKind
  isNullable : Bool
  paramSymbol : Nat
  boundRaw : Option Nat
  deriving Repr, DecidableEq

private def decodeKind (tag : UInt8) : TypeKind :=
  match tag.toNat with
  | 1 => .typeParam
  | 2 => .primitive
  | 3 => .classType
  | 4 => .stringStruct
  | 5 => .functionType
  | 6 => .kClassType
  | 7 => .nothing
  | _ => .other

def parseNode (bytes : List UInt8) : Option (TypeNode × List UInt8) :=
  match bytes with
  | t0 :: t1 :: t2 :: t3 :: kind :: nullable :: hasBound :: _pad :: s0 :: s1 :: s2 :: s3 :: b0 :: b1 :: b2 :: b3 :: rest =>
    let word (a b c d : UInt8) : Nat :=
      a.toNat + b.toNat * 256 + c.toNat * 65536 + d.toNat * 16777216
    some ({
      typeRaw := word t0 t1 t2 t3
      kind := decodeKind kind
      isNullable := nullable != 0
      paramSymbol := word s0 s1 s2 s3
      boundRaw := if hasBound != 0 then some (word b0 b1 b2 b3) else none
    }, rest)
  | _ => none

def parseNodes (bytes : List UInt8) (count : Nat) : List TypeNode :=
  go bytes [] count
where
  go (bytes : List UInt8) (nodes : List TypeNode) : Nat → List TypeNode
    | 0 => nodes.reverse
    | count + 1 =>
      match parseNode bytes with
      | some (node, rest) => go rest (node :: nodes) count
      | none => nodes.reverse

def findNode (nodes : List TypeNode) (raw : Nat) : Option TypeNode :=
  nodes.find? (·.typeRaw == raw)

private def resolveBound (nodes : List TypeNode) (visited : List Nat) (current : Nat)
    (sawNullable : Bool) (stopAtNullable : Bool) : Nat → Option TypeNode × Bool
  | 0 => (none, true)
  | fuel + 1 =>
    match findNode nodes current with
    | none => (none, true)
    | some node =>
      let sawNullable := sawNullable || node.isNullable
      if node.kind != .typeParam then
        (some node, sawNullable)
      else if (stopAtNullable && sawNullable) || visited.contains node.paramSymbol then
        (none, true)
      else
        match node.boundRaw with
        | none => (none, true)
        | some bound =>
          resolveBound nodes (node.paramSymbol :: visited) bound sawNullable stopAtNullable fuel

def acceptsNull (nodes : List TypeNode) (start : Nat) : Bool :=
  (resolveBound nodes [] start false true (nodes.length + 1)).2

def terminalBound (nodes : List TypeNode) (start : Nat) : Option TypeNode :=
  (resolveBound nodes [] start false false (nodes.length + 1)).1

def checkBound (nodes : List TypeNode) (start : Nat) (stopAtNullable : Bool) : Option Nat :=
  match (resolveBound nodes [] start false stopAtNullable (nodes.length + 1)).1 with
  | some node => if node.isNullable then none else some node.typeRaw
  | none => none

def barrierCheckType (nodes : List TypeNode) (start : Nat) : Option Nat :=
  checkBound nodes start false

structure CastPlan where
  targetRaw : Nat
  dispatchBoundRaw : Nat
  targetNullable : Bool
  deriving Repr, DecidableEq

def argumentCastPlan (nodes : List TypeNode) (implementation dispatch implementationStart
    dispatchStart nullableAnyRaw : Nat) (allowNonTypeParameterDispatch : Bool) : Option CastPlan := do
  let dispatchNode ← findNode nodes dispatch
  if !allowNonTypeParameterDispatch && dispatchNode.kind != .typeParam then
    none
  else
    let (target, acceptsAtStart) :=
      resolveBound nodes [] implementationStart false false (nodes.length + 1)
    let target ← target
    let targetNullable ←
      match target.kind with
      | .primitive =>
        some (if implementation == implementationStart then acceptsAtStart else acceptsNull nodes implementation)
      | .classType | .stringStruct | .functionType | .kClassType | .nothing => some true
      | _ => none
    let dispatchBoundRaw := ((terminalBound nodes dispatchStart).map (·.typeRaw)).getD nullableAnyRaw
    some ⟨target.typeRaw, dispatchBoundRaw, targetNullable⟩

def needsArgumentCast (dispatchIsSubtype : Bool) : Bool :=
  !dispatchIsSubtype

theorem needsArgumentCast_iff (dispatchIsSubtype : Bool) :
    needsArgumentCast dispatchIsSubtype = true ↔ dispatchIsSubtype = false := by
  cases dispatchIsSubtype <;> decide

theorem nullable_intermediate_accepts_null_instance :
    acceptsNull [
      ⟨1, .typeParam, false, 10, some 2⟩,
      ⟨2, .typeParam, true, 11, some 3⟩,
      ⟨3, .other, false, 0, none⟩
    ] 1 = true := by
  native_decide

theorem nonnull_terminal_does_not_accept_null_instance :
    acceptsNull [
      ⟨1, .typeParam, false, 10, some 2⟩,
      ⟨2, .other, false, 0, none⟩
    ] 1 = false := by
  native_decide

theorem nullable_terminal_accepts_null_and_has_no_check_type_instance :
    acceptsNull [⟨1, .other, true, 0, none⟩] 1 = true ∧
    barrierCheckType [⟨1, .other, true, 0, none⟩] 1 = none := by
  native_decide

theorem self_reference_defaults_to_nullable_and_no_check_type_instance :
    acceptsNull [⟨1, .typeParam, false, 10, some 1⟩] 1 = true ∧
    barrierCheckType [⟨1, .typeParam, false, 10, some 1⟩] 1 = none := by
  native_decide

theorem nonnull_terminal_is_check_type_instance :
    barrierCheckType [
      ⟨1, .typeParam, false, 10, some 2⟩,
      ⟨2, .other, false, 0, none⟩
    ] 1 = some 2 := by
  native_decide

theorem nullable_intermediate_does_not_end_barrier_check_instance :
    barrierCheckType [
      ⟨1, .typeParam, false, 10, some 2⟩,
      ⟨2, .typeParam, true, 11, some 3⟩,
      ⟨3, .other, false, 0, none⟩
    ] 1 = some 3 := by
  native_decide

end ParserProofs.ErasedBridgeChecks
