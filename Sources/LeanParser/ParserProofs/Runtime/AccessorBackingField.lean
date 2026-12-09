import Std.Data.HashSet

namespace AccessorBackingField

inductive Shape where
  | leaf | read | write | compoundWrite | unary | binary | ternary
  | sequence | leadingSequence | leadingSequenceTrailing | sequenceTrailing
  | whenExpr | localFunction | lambda | nominalDeclaration | objectLiteral | doWhile
  deriving DecidableEq

def decodeShape (code : UInt8) : Shape :=
  match code &&& 0x7F with
  | 1 => .read
  | 2 => .write
  | 3 => .compoundWrite
  | 4 => .unary
  | 5 => .binary
  | 6 => .ternary
  | 7 => .sequence
  | 8 => .leadingSequence
  | 9 => .leadingSequenceTrailing
  | 10 => .sequenceTrailing
  | 11 => .whenExpr
  | 12 => .localFunction
  | 13 => .lambda
  | 14 => .nominalDeclaration
  | 15 => .objectLiteral
  | 16 => .doWhile
  | _ => .leaf

def needsBinding (shape : Shape) (sameName : Bool) : Bool :=
  match shape with
  | .read | .write | .compoundWrite => sameName
  | _ => false

inductive Slot where
  | root | first | second | third | sequence | branchCondition | branchGuard | branchBody
  deriving DecidableEq

inductive Children where
  | single (slot : Slot)
  | many (slot : Slot)
  | branches
  deriving DecidableEq

def childOrder : Shape → List Children
  | .leaf | .read | .nominalDeclaration | .objectLiteral => []
  | .write | .compoundWrite | .unary | .lambda => [.single .first]
  | .binary => [.single .first, .single .second]
  | .doWhile => [.single .second, .single .first]
  | .ternary => [.single .first, .single .second, .single .third]
  | .sequence | .localFunction => [.many .sequence]
  | .leadingSequence => [.single .first, .many .sequence]
  | .leadingSequenceTrailing => [.single .first, .many .sequence, .single .third]
  | .sequenceTrailing => [.many .sequence, .single .third]
  | .whenExpr => [.single .first, .branches, .single .third]

theorem bindingsRequireSameName (shape : Shape) : needsBinding shape false = false := by
  cases shape <;> rfl

theorem nestedDeclarationBoundaries :
    childOrder .nominalDeclaration = [] ∧ childOrder .objectLiteral = [] ∧
    childOrder .localFunction = [.many .sequence] ∧ childOrder .lambda = [.single .first] := by decide

theorem writesCheckBindingAndKeepValue :
    needsBinding .write true = true ∧ needsBinding .compoundWrite true = true ∧
    childOrder .write = [.single .first] ∧ childOrder .compoundWrite = [.single .first] := by decide

abbrev ReadChild := Slot → USize → USize → IO (Option UInt32)

private def appendMany (read : ReadChild) (slot : Slot) (branch : USize)
    (children : Array UInt32) : IO (Array UInt32) := do
  let mut children := children
  let mut index : USize := 0
  repeat
    let some child ← read slot branch index | break
    children := children.push child
    index := index + 1
  return children

private def appendBranches (read : ReadChild) (children : Array UInt32) : IO (Array UInt32) := do
  let mut children := children
  let mut index : USize := 0
  repeat
    let some body ← read .branchBody index 0 | break
    children ← appendMany read .branchCondition index children
    if let some guardID ← read .branchGuard index 0 then
      children := children.push guardID
    children := children.push body
    index := index + 1
  return children

private def readChildren (read : ReadChild) (shape : Shape) : IO (Array UInt32) := do
  let mut children := #[]
  for group in childOrder shape do
    match group with
    | .single slot =>
      if let some child ← read slot 0 0 then
        children := children.push child
    | .many slot => children ← appendMany read slot 0 children
    | .branches => children ← appendBranches read children
  return children

def scan (inspect : UInt32 → IO (Shape × Bool)) (binds : UInt32 → IO Bool)
    (read : ReadChild) : IO Bool := do
  let mut rootIndex : USize := 0
  let mut pending : List UInt32 := []
  let mut visited : Std.HashSet UInt32 := {}
  repeat
    if pending.isEmpty then
      let some root ← read .root 0 rootIndex | break
      rootIndex := rootIndex + 1
      pending := [root]
    let id :: rest := pending | break
    pending := rest
    if visited.contains id then continue
    visited := visited.insert id
    let (shape, sameName) ← inspect id
    if needsBinding shape sameName then
      if ← binds id then return true
    let children ← readChildren read shape
    pending := children.foldr List.cons rest
  return false

@[extern "kswiftk_lean_accessor_inspect"]
opaque inspectRaw (context : USize) (id : UInt32) : IO UInt8

@[extern "kswiftk_lean_accessor_bind"]
opaque bindRaw (context : USize) (id : UInt32) : IO Bool

@[extern "kswiftk_lean_accessor_read"]
opaque readRaw (context : USize) (slot : UInt8) (branch index : USize) : IO UInt64

@[export kswiftk_lean_scan_accessor_backing_field]
def scanFrom (context : USize) : IO UInt64 := do
  let found ← scan
    (fun id => do
      let code ← inspectRaw context id
      return (decodeShape code, code &&& 0x80 != 0))
    (bindRaw context)
    (fun slot branch index => do
      let raw ← readRaw context (UInt8.ofNat slot.toCtorIdx) branch index
      return if raw > 0xFFFFFFFF then none else some raw.toUInt32)
  return if found then 1 else 0

end AccessorBackingField
