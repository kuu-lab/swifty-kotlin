set_option warningAsError true

namespace ParserProofs.ErasedBridgeChecks

structure TypeNode where
  typeRaw : Nat
  isTypeParam : Bool
  isNullable : Bool
  paramSymbol : Nat
  boundRaw : Option Nat
  deriving Repr, DecidableEq

structure CheckResult where
  acceptsNull : Bool
  hasCheckType : Bool
  checkTypeRaw : Nat
  deriving Repr, DecidableEq

def parseNode (bytes : List UInt8) : Option (TypeNode × List UInt8) :=
  match bytes with
  | t0 :: t1 :: t2 :: t3 :: kind :: nullable :: hasBound :: _pad :: s0 :: s1 :: s2 :: s3 :: b0 :: b1 :: b2 :: b3 :: rest =>
    let word (a b c d : UInt8) : Nat :=
      a.toNat + b.toNat * 256 + c.toNat * 65536 + d.toNat * 16777216
    some ({
      typeRaw := word t0 t1 t2 t3
      isTypeParam := kind != 0
      isNullable := nullable != 0
      paramSymbol := word s0 s1 s2 s3
      boundRaw := if hasBound != 0 then some (word b0 b1 b2 b3) else none
    }, rest)
  | _ => none

def parseNodes (bytes : List UInt8) : Nat → List TypeNode
  | 0 => []
  | count + 1 =>
    match parseNode bytes with
    | some (node, rest) => node :: parseNodes rest count
    | none => []

def findNode (nodes : List TypeNode) (raw : Nat) : Option TypeNode :=
  nodes.find? (·.typeRaw == raw)

def containsNat (values : List Nat) (needle : Nat) : Bool :=
  values.any (· == needle)

def nullableResult : CheckResult := ⟨true, false, 0⟩
def missingCheckResult : CheckResult := ⟨true, false, 0⟩

def step (acceptsMode : Bool) (nodes : List TypeNode) (visited : List Nat) (current : Nat) : Nat → CheckResult
  | 0 => missingCheckResult
  | fuel + 1 =>
    match findNode nodes current with
    | none => missingCheckResult
    | some node =>
      if !node.isTypeParam then
        if node.isNullable then
          ⟨true, false, 0⟩
        else
          ⟨false, true, node.typeRaw⟩
      else if acceptsMode && node.isNullable then
        nullableResult
      else if containsNat visited node.paramSymbol then
        missingCheckResult
      else
        match node.boundRaw with
        | none => missingCheckResult
        | some bound => step acceptsMode nodes (visited ++ [node.paramSymbol]) bound fuel

def acceptsNull (nodes : List TypeNode) (start : Nat) : Bool :=
  (step true nodes [] start (nodes.length + 1)).acceptsNull

def barrierCheckType (nodes : List TypeNode) (start : Nat) : Option Nat :=
  let result := step false nodes [] start (nodes.length + 1)
  if result.hasCheckType then some result.checkTypeRaw else none

theorem nullable_intermediate_accepts_null_instance :
    acceptsNull [
      ⟨1, true, false, 10, some 2⟩,
      ⟨2, true, true, 11, some 3⟩,
      ⟨3, false, false, 0, none⟩
    ] 1 = true := by
  native_decide

theorem nonnull_terminal_does_not_accept_null_instance :
    acceptsNull [
      ⟨1, true, false, 10, some 2⟩,
      ⟨2, false, false, 0, none⟩
    ] 1 = false := by
  native_decide

theorem nullable_terminal_accepts_null_and_has_no_check_type_instance :
    acceptsNull [⟨1, false, true, 0, none⟩] 1 = true ∧
    barrierCheckType [⟨1, false, true, 0, none⟩] 1 = none := by
  native_decide

theorem self_reference_defaults_to_nullable_and_no_check_type_instance :
    acceptsNull [⟨1, true, false, 10, some 1⟩] 1 = true ∧
    barrierCheckType [⟨1, true, false, 10, some 1⟩] 1 = none := by
  native_decide

theorem nonnull_terminal_is_check_type_instance :
    barrierCheckType [
      ⟨1, true, false, 10, some 2⟩,
      ⟨2, false, false, 0, none⟩
    ] 1 = some 2 := by
  native_decide

theorem nullable_intermediate_does_not_end_barrier_check_instance :
    barrierCheckType [
      ⟨1, true, false, 10, some 2⟩,
      ⟨2, true, true, 11, some 3⟩,
      ⟨3, false, false, 0, none⟩
    ] 1 = some 3 := by
  native_decide

end ParserProofs.ErasedBridgeChecks
