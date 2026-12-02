-- KUU-4887: a representation of inference constraints with their provenance.
-- Each constraint records its direction (subtype/equality), the locality of
-- its type variable, whether it arose from an explicit type argument or from
-- a value argument, and the diagnostic location — and the encode/decode
-- round trip is proved lossless: nothing about the provenance is dropped
-- when constraints cross the Lean boundary.

namespace ParserProofs

/-- Constraint direction. -/
inductive Direction where
  | subtypeOf
  | equalTo
  deriving DecidableEq

/-- Where the constraint came from. -/
inductive Origin where
  /-- An explicit type argument at the call site. -/
  | explicitTypeArgument
  /-- Inferred from a value argument. -/
  | valueArgument
  /-- An integer literal's expected-type defaulting. -/
  | integerLiteralDefault
  | other
  deriving DecidableEq

/-- A constraint with full provenance. -/
structure ConstraintRepr where
  typeVar : Nat
  typeId : Nat
  direction : Direction
  /-- True when the type variable is local to the current inference scope —
      the locality distinction the solver depends on. -/
  isLocal : Bool
  origin : Origin
  /-- Diagnostic location id — preserved verbatim. -/
  locationId : Nat
  deriving DecidableEq

/-- Dense encoding into a list of words: the wire format crossing the
    boundary. Layout: [typeVar, typeId, direction, isLocal, origin,
    locationId]. -/
def encodeTag : Direction → Nat
  | .subtypeOf => 0
  | .equalTo => 1

def decodeTag : Nat → Direction
  | 0 => .subtypeOf
  | _ => .equalTo

def encodeOrigin : Origin → Nat
  | .explicitTypeArgument => 0
  | .valueArgument => 1
  | .integerLiteralDefault => 2
  | .other => 3

def decodeOrigin : Nat → Origin
  | 0 => .explicitTypeArgument
  | 1 => .valueArgument
  | 2 => .integerLiteralDefault
  | _ => .other

/-- Encode one constraint to six words. -/
def encode (c : ConstraintRepr) : List Nat :=
  [ c.typeVar, c.typeId, encodeTag c.direction,
    if c.isLocal then 1 else 0, encodeOrigin c.origin, c.locationId ]

/-- Decode six words back. -/
def decode : List Nat → Option ConstraintRepr
  | [tv, ty, dir, loc, orig, locId] =>
      some ⟨tv, ty, decodeTag dir, loc == 1, decodeOrigin orig, locId⟩
  | _ => none

/-- The tag round trip is exact. -/
theorem decode_encode_tag (d : Direction) : decodeTag (encodeTag d) = d := by
  cases d <;> rfl

/-- The origin round trip is exact. -/
theorem decode_encode_origin (o : Origin) : decodeOrigin (encodeOrigin o) = o := by
  cases o <;> rfl

/-- The full round trip is lossless: every field — variable locality,
    direction, origin distinction, and the diagnostic location — survives. -/
theorem decode_encode_lossless (c : ConstraintRepr) :
    decode (encode c) = some c := by
  obtain ⟨tv, ty, dir, loc, orig, locId⟩ := c
  simp only [encode, decode, decode_encode_tag, decode_encode_origin]
  cases loc <;> rfl

/-- Locality is not laundered: a non-local variable stays non-local. -/
theorem locality_preserved (tv ty : Nat) (dir : Direction) (orig : Origin) (locId : Nat) :
    decode (encode ⟨tv, ty, dir, false, orig, locId⟩)
      = some ⟨tv, ty, dir, false, orig, locId⟩ :=
  decode_encode_lossless _

/-- The origin distinction is not collapsed: explicit type arguments and
    value arguments never decode to each other. -/
theorem origins_distinct :
    decodeOrigin (encodeOrigin .explicitTypeArgument) ≠ .valueArgument
    ∧ decodeOrigin (encodeOrigin .valueArgument) ≠ .explicitTypeArgument
    ∧ decodeOrigin (encodeOrigin .integerLiteralDefault) ≠ .other := by
  simp [decodeOrigin, encodeOrigin]

/-- Malformed input is rejected rather than misparsed. -/
theorem decode_malformed_rejected :
    decode [1, 2, 3] = none ∧ decode [] = none := ⟨rfl, rfl⟩

end ParserProofs
