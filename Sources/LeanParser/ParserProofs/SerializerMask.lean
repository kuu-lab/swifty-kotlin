/-
KUU-5011: serializer required-field inspection and default-value masks.

Given the element count and per-element optional flags, produces the
`all`/`optional`/`required` masks the generated deserializer uses, plus the
missing-field decision and the default-constructor bitmask for a given
`seen` mask. Masks are computed over Nat bit operations; the host maps them
onto signed 32-bit ints (at most 31 elements, so bit 31 never participates
except in the count >= 32 case where allMask is all ones).
-/

namespace ParserProofs

/-- allMask: bits 0..<count set, or all ones when count >= 32. -/
def smAllMask (count : Nat) : Nat :=
  if count >= 32 then 0xFFFFFFFF else (1 <<< count) - 1

/-- optionalMask: bits of the elements carrying a default value. -/
def smOptionalMask (count : Nat) (hasDefault : Nat → Bool) : Nat :=
  (List.range count).foldl (fun acc i => if hasDefault i then acc ||| (1 <<< i) else acc) 0

/-- requiredMask: elements without defaults, within allMask. -/
def smRequiredMask (allMask optionalMask : Nat) : Nat :=
  allMask - (allMask &&& optionalMask)

/-- Missing-field decision: some required bit is unread. -/
def smMissing (seen requiredMask : Nat) : Bool :=
  (seen &&& requiredMask) != requiredMask

/-- Default-constructor bitmask: optional bits that were not read. -/
def smDefaults (seen optionalMask : Nat) : Nat :=
  optionalMask - (seen &&& optionalMask)

/-- Full plan from element count + optional flags. -/
def smPlan (count : Nat) (hasDefault : Nat → Bool) : Nat × Nat × Nat :=
  let all := smAllMask count
  let optional := smOptionalMask count hasDefault
  (all, optional, smRequiredMask all optional)

end ParserProofs
