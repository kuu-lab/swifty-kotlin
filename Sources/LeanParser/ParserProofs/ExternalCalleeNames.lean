import Std.Data.HashMap.Lemmas

set_option warningAsError true

namespace ParserProofs.ExternalCalleeNames

inductive CalleeKind where
  | ordinary
  | stringLength
  | bitwiseAnd
  | bitwiseOr
  | bitwiseXor
  | doubleRoundToInt
  | floatRoundToInt
  | doubleRoundToLong
  | floatRoundToLong
  | assert
  | assertLazy
deriving Repr, DecidableEq

inductive PrimitiveAlias where
  | none
  | bitwiseAnd
  | bitwiseOr
  | bitwiseXor
  | doubleRoundToInt
  | floatRoundToInt
  | doubleRoundToLong
  | floatRoundToLong
  | preconditionAssert
  | preconditionAssertLazy
deriving Repr, DecidableEq

def isBitwisePrimitive : CalleeKind → Bool
  | .bitwiseAnd | .bitwiseOr | .bitwiseXor => true
  | _ => false

def unconditionalPrimitiveAlias : CalleeKind → PrimitiveAlias
  | .bitwiseAnd => .bitwiseAnd
  | .bitwiseOr => .bitwiseOr
  | .bitwiseXor => .bitwiseXor
  | .doubleRoundToInt => .doubleRoundToInt
  | .floatRoundToInt => .floatRoundToInt
  | .doubleRoundToLong => .doubleRoundToLong
  | .floatRoundToLong => .floatRoundToLong
  | .assert => .preconditionAssert
  | .assertLazy => .preconditionAssertLazy
  | _ => .none

def primitiveAlias (kind : CalleeKind) (hasValidResolvedSymbol : Bool) : PrimitiveAlias :=
  if isBitwisePrimitive kind && hasValidResolvedSymbol then
    .none
  else
    unconditionalPrimitiveAlias kind

theorem resolved_bitwise_primitive_has_no_alias (kind : CalleeKind)
    (bitwise : isBitwisePrimitive kind = true) :
    primitiveAlias kind true = .none := by
  simp [primitiveAlias, bitwise]

theorem unresolved_primitive_uses_alias_table (kind : CalleeKind) :
    primitiveAlias kind false = unconditionalPrimitiveAlias kind := by
  simp [primitiveAlias]

theorem nonbitwise_alias_is_independent_of_resolution (kind : CalleeKind)
    (notBitwise : isBitwisePrimitive kind = false) (resolved : Bool) :
    primitiveAlias kind resolved = unconditionalPrimitiveAlias kind := by
  simp [primitiveAlias, notBitwise]

theorem ordinary_callee_has_no_primitive_alias (resolved : Bool) :
    primitiveAlias .ordinary resolved = .none := by
  cases resolved <;> rfl

theorem string_length_has_no_primitive_alias (resolved : Bool) :
    primitiveAlias .stringLength resolved = .none := by
  cases resolved <;> rfl

def effectiveEntryKey (rawKey canonicalStringLengthKey : Nat)
    (kind : CalleeKind) (argumentCount : Nat) : Nat :=
  if kind = .stringLength ∧ argumentCount = 1 then
    canonicalStringLengthKey
  else
    rawKey

theorem string_length_unary_uses_canonical_entry (rawKey canonicalStringLengthKey : Nat) :
    effectiveEntryKey rawKey canonicalStringLengthKey .stringLength 1 = canonicalStringLengthKey := by
  simp [effectiveEntryKey]

theorem string_length_nonunary_keeps_raw_entry (rawKey canonicalStringLengthKey argumentCount : Nat)
    (nonunary : argumentCount ≠ 1) :
    effectiveEntryKey rawKey canonicalStringLengthKey .stringLength argumentCount = rawKey := by
  simp [effectiveEntryKey, nonunary]

theorem ordinary_entry_keeps_raw_key (rawKey canonicalStringLengthKey argumentCount : Nat) :
    effectiveEntryKey rawKey canonicalStringLengthKey .ordinary argumentCount = rawKey := by
  simp [effectiveEntryKey]

def recordArgumentCount (counts : Std.HashMap Nat Nat) (rawKey canonicalStringLengthKey : Nat)
    (kind : CalleeKind) (argumentCount : Nat) : Std.HashMap Nat Nat :=
  let key := effectiveEntryKey rawKey canonicalStringLengthKey kind argumentCount
  counts.insert key (max (counts.getD key 0) argumentCount)

theorem record_argument_count_keeps_maximum (counts : Std.HashMap Nat Nat)
    (rawKey canonicalStringLengthKey : Nat) (kind : CalleeKind) (argumentCount : Nat) :
    let key := effectiveEntryKey rawKey canonicalStringLengthKey kind argumentCount
    (recordArgumentCount counts rawKey canonicalStringLengthKey kind argumentCount)[key]? =
      some (max (counts.getD key 0) argumentCount) := by
  simp [recordArgumentCount]

theorem record_argument_count_preserves_other_keys (counts : Std.HashMap Nat Nat)
    (rawKey canonicalStringLengthKey other : Nat) (kind : CalleeKind) (argumentCount : Nat)
    (distinct : effectiveEntryKey rawKey canonicalStringLengthKey kind argumentCount ≠ other) :
    (recordArgumentCount counts rawKey canonicalStringLengthKey kind argumentCount)[other]? =
      counts[other]? := by
  simp [recordArgumentCount, Std.HashMap.getElem?_insert, distinct]

theorem primitive_entry_keeps_raw_key (kind : CalleeKind)
    (primitive : unconditionalPrimitiveAlias kind ≠ .none)
    (rawKey canonicalStringLengthKey argumentCount : Nat) :
    effectiveEntryKey rawKey canonicalStringLengthKey kind argumentCount = rawKey := by
  cases kind <;> simp [unconditionalPrimitiveAlias] at primitive <;> simp [effectiveEntryKey]

def encodeCalleeKind : CalleeKind → UInt64
  | .ordinary => 0
  | .stringLength => 1
  | .bitwiseAnd => 2
  | .bitwiseOr => 3
  | .bitwiseXor => 4
  | .doubleRoundToInt => 5
  | .floatRoundToInt => 6
  | .doubleRoundToLong => 7
  | .floatRoundToLong => 8
  | .assert => 9
  | .assertLazy => 10

def decodeCalleeKind : UInt64 → CalleeKind
  | 1 => .stringLength
  | 2 => .bitwiseAnd
  | 3 => .bitwiseOr
  | 4 => .bitwiseXor
  | 5 => .doubleRoundToInt
  | 6 => .floatRoundToInt
  | 7 => .doubleRoundToLong
  | 8 => .floatRoundToLong
  | 9 => .assert
  | 10 => .assertLazy
  | _ => .ordinary

def encodePrimitiveAlias : PrimitiveAlias → UInt64
  | .none => 0
  | .bitwiseAnd => 1
  | .bitwiseOr => 2
  | .bitwiseXor => 3
  | .doubleRoundToInt => 4
  | .floatRoundToInt => 5
  | .doubleRoundToLong => 6
  | .floatRoundToLong => 7
  | .preconditionAssert => 8
  | .preconditionAssertLazy => 9

theorem decode_encode_callee_kind (kind : CalleeKind) :
    decodeCalleeKind (encodeCalleeKind kind) = kind := by
  cases kind <;> rfl

end ParserProofs.ExternalCalleeNames
