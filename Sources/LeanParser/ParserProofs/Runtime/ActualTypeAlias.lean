import ParserProofs.ActualTypeAlias

namespace ParserProofs.Runtime.ActualTypeAlias

open ParserProofs.ActualTypeAlias

@[extern "kswiftk_lean_actual_typealias_lookup"]
private opaque readFact (context : USize) (field : UInt8) (id : UInt32) : IO UInt64

-- UINT64_MAX marks absent facts. Class type facts store their symbol in the low 32 bits
-- and non-nullability in bit 32. Symbol facts store the kind and the expect bit at bit 8.
private def lookup (context : USize) : Lookup IO where
  underlyingClass id := do
    let fact ← readFact context 0 id
    return if fact == UInt64.ofNat (2 ^ 64 - 1) then none else some (fact.toUInt32, fact >>> 32 != 0)
  symbol id := do
    let fact ← readFact context 1 id
    return if fact == UInt64.ofNat (2 ^ 64 - 1) then none else some ⟨fact.toUInt8, fact >>> 8 != 0⟩
  actual id := do
    let fact ← readFact context 2 id
    return if fact >>> 32 == 0 then some fact.toUInt32 else none
  parent id := do
    let fact ← readFact context 3 id
    return if fact >>> 32 == 0 then some fact.toUInt32 else none

@[export kswiftk_lean_actual_typealias_target]
def target (context : USize) (start : UInt32) (resolveMemberOwner : UInt8) : IO UInt64 := do
  let result ← if resolveMemberOwner == 0 then targetClass (lookup context) start else memberOwner (lookup context) start
  return (result.map UInt32.toUInt64).getD (UInt64.ofNat (2 ^ 32))

@[export kswiftk_lean_actual_typealias_member]
def member (context : USize) (owner : UInt32) (expectedKind : UInt8) (candidate : UInt32)
    (kind : UInt8) : IO UInt64 := do
  return if ← memberMatches (lookup context) owner expectedKind candidate kind then 1 else 0

end ParserProofs.Runtime.ActualTypeAlias
