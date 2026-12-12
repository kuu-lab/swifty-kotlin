import Init.Omega

set_option warningAsError true

namespace ParserProofs.ZipCompressionPlan

inductive Action where
  | stored
  | deflate
  | unsupported
  deriving DecidableEq

def action (method : Nat) : Action :=
  if method == 0 then .stored else if method == 8 then .deflate else .unsupported

def storedPayloadValid (compressedSize uncompressedSize : Nat) : Bool :=
  compressedSize == uncompressedSize

theorem stored_method_selects_stored_payload :
    action 0 = .stored := rfl

theorem deflate_method_selects_inflate_payload :
    action 8 = .deflate := rfl

theorem other_methods_are_unsupported :
    action 1 = .unsupported ∧ action 99 = .unsupported ∧ action 65535 = .unsupported := by native_decide

theorem stored_size_requires_exact_compressed_size :
    storedPayloadValid 3 3 = true ∧ storedPayloadValid 2 3 = false ∧ storedPayloadValid 4 3 = false := by native_decide

end ParserProofs.ZipCompressionPlan

namespace ParserProofs.ZipDirectory

structure Input where
  size : Nat
  readByte : Nat → UInt8

private def u16 (input : Input) (offset : Nat) : Nat :=
  (input.readByte offset).toNat + 256 * (input.readByte (offset + 1)).toNat

private def u32 (input : Input) (offset : Nat) : Nat :=
  u16 input offset + 65536 * u16 input (offset + 2)

structure ByteRange (size : Nat) where
  start : Nat
  stop : Nat
  ordered : start ≤ stop
  bounded : stop ≤ size

structure Entry (size : Nat) where
  name : ByteRange size
  payload : ByteRange size
  method : Nat
  crc : Nat
  uncompressedSize : Nat

inductive DecodeError (size : Nat) where
  | notZip
  | truncated
  | multiDisk
  | zip64
  | corruptLocalHeader (name : ByteRange size)
  | entryExpansionLimit (name : ByteRange size)
  | totalExpansionLimit

structure Limits where
  entryBytes : Int
  totalBytes : Int

-- Fuel is the number of candidates left in the bounded EOCD comment window.
private def searchEnd (input : Input) (offset : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if u32 input offset == 0x06054B50 &&
        offset + 22 + u16 input (offset + 20) == input.size then
      some offset
    else
      searchEnd input (offset - 1) fuel

private def findEnd (input : Input) : Option Nat :=
  if input.size < 22 then none
  else
    let last := input.size - 22
    searchEnd input last (min last 65536 + 1)

private def decodeEntry (input : Input) (limits : Limits) (offset total : Nat) :
    Except (DecodeError input.size) (Entry input.size × Nat) := do
  if offset + 46 > input.size || u32 input offset != 0x02014B50 then
    throw .truncated
  let method := u16 input (offset + 10)
  let crc := u32 input (offset + 16)
  let compressed := u32 input (offset + 20)
  let uncompressed := u32 input (offset + 24)
  let nameStart := offset + 46
  let nameStop := nameStart + u16 input (offset + 28)
  let next := nameStop + u16 input (offset + 30) + u16 input (offset + 32)
  let localOffset := u32 input (offset + 42)
  if hName : nameStop ≤ input.size then
    let name : ByteRange input.size := ⟨nameStart, nameStop, Nat.le_add_right .., hName⟩
    if compressed == 0xFFFFFFFF || uncompressed == 0xFFFFFFFF || localOffset == 0xFFFFFFFF then
      throw .zip64
    if Int.ofNat uncompressed > limits.entryBytes then
      throw (.entryExpansionLimit name)
    if Int.ofNat (total + uncompressed) > limits.totalBytes then
      throw .totalExpansionLimit
    if localOffset + 30 > input.size || u32 input localOffset != 0x04034B50 then
      throw (.corruptLocalHeader name)
    let start := localOffset + 30 + u16 input (localOffset + 26) + u16 input (localOffset + 28)
    -- The central directory supplies the sizes, including for data descriptors.
    let stop := start + compressed
    if hPayload : stop ≤ input.size then
      let payload : ByteRange input.size := ⟨start, stop, Nat.le_add_right .., hPayload⟩
      return (⟨name, payload, method, crc, uncompressed⟩, next)
    else
      throw .truncated
  else
    throw .truncated

-- Each step consumes one of the declared records, even for repeated names.
private def scan (input : Input) (limits : Limits) (offset total : Nat)
    (entries : Array (Entry input.size)) :
    Nat → Except (DecodeError input.size) (Array (Entry input.size))
  | 0 => .ok entries
  | remaining + 1 =>
    match decodeEntry input limits offset total with
    | .error error => .error error
    | .ok (entry, next) =>
      scan input limits next (total + entry.uncompressedSize) (entries.push entry) remaining

def decode (input : Input) (limits : Limits) :
    Except (DecodeError input.size) (Array (Entry input.size)) := do
  let some endOffset := findEnd input | throw .notZip
  let count := u16 input (endOffset + 10)
  let size := u32 input (endOffset + 12)
  let offset := u32 input (endOffset + 16)
  if offset + size > input.size then
    throw .truncated
  if u16 input (endOffset + 4) != 0 || u16 input (endOffset + 6) != 0 ||
      u16 input (endOffset + 8) != count then
    throw .multiDisk
  scan input limits offset 0 #[] count

-- The structural recursion in searchEnd and scan bounds the number of steps.
private theorem scan_size (input : Input) (limits : Limits) (remaining offset total : Nat)
    (earlier result : Array (Entry input.size))
    (success : scan input limits offset total earlier remaining = .ok result) :
    result.size = earlier.size + remaining := by
  induction remaining generalizing offset total earlier with
  | zero => simpa [scan] using (congrArg Array.size (Except.ok.inj success)).symm
  | succ remaining ih =>
    cases step : decodeEntry input limits offset total with
    | error error => simp [scan, step] at success
    | ok pair =>
      obtain ⟨entry, next⟩ := pair
      rw [scan, step] at success
      have size := ih next (total + entry.uncompressedSize) (earlier.push entry) success
      simp only [Array.size_push] at size
      omega

theorem decode_entry_count_bounded (input : Input) (limits : Limits)
    (entries : Array (Entry input.size)) (success : decode input limits = .ok entries) :
    entries.size < 65536 := by
  cases endRecord : findEnd input with
  | none => simp [decode, endRecord] at success
  | some endOffset =>
    simp only [decode, endRecord] at success
    split at success
    · contradiction
    · split at success
      · contradiction
      · have count := scan_size input limits _ _ _ #[] entries success
        rw [count]
        have low := UInt8.toNat_lt (input.readByte (endOffset + 10))
        have high := UInt8.toNat_lt (input.readByte (endOffset + 10 + 1))
        simp only [Array.size_empty, Nat.zero_add, u16]
        omega

theorem entry_ranges_bounded (entry : Entry size) :
    entry.name.start ≤ entry.name.stop ∧ entry.name.stop ≤ size ∧
    entry.payload.start ≤ entry.payload.stop ∧ entry.payload.stop ≤ size :=
  ⟨entry.name.ordered, entry.name.bounded, entry.payload.ordered, entry.payload.bounded⟩

-- Model one lookup in the host dictionary. The host supplies name equality
-- after UTF-8 decoding, including Swift's canonical-equivalence semantics.
private def updateLookup (matchesName : α → Bool) (found : Option α) (entry : α) : Option α :=
  if matchesName entry then some entry else found

theorem last_matching_entry_wins (matchesName : α → Bool) (earlier suffix : List α) (entry : α)
    (matchesEntry : matchesName entry = true) (later : ∀ other ∈ suffix, matchesName other = false) :
    (earlier ++ [entry] ++ suffix).foldl (updateLookup matchesName) none = some entry := by
  simp only [List.foldl_append, List.foldl_cons, List.foldl_nil, updateLookup, matchesEntry,
    ite_true]
  induction suffix with
  | nil => rfl
  | cons head tail ih =>
    simp [updateLookup, later head (by simp), ih (fun other mem => later other (by simp [mem]))]

end ParserProofs.ZipDirectory
