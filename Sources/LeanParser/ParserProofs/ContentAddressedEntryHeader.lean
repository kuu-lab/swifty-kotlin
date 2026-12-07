import Std

namespace ParserProofs.ContentAddressedEntryHeader

def magic : List UInt8 := "KSWKCAS1\n".toUTF8.data.toList

def digestLength : Nat := 64

def newline : UInt8 := 10

def headerSize : Nat := magic.length + digestLength + 1

def isLowerHex (byte : UInt8) : Bool :=
  (0x30 ≤ byte && byte ≤ 0x39) || (0x61 ≤ byte && byte ≤ 0x66)

def validDigest (bytes : List UInt8) : Bool :=
  bytes.length == digestLength && bytes.all isLowerHex

def encodeHeader (digest : List UInt8) : List UInt8 :=
  magic ++ digest ++ [newline]

def scanHeader (entry : List UInt8) : Option (List UInt8) :=
  let rest := entry.drop magic.length
  let digest := rest.take digestLength
  if entry.take magic.length == magic && validDigest digest &&
      (rest.drop digestLength).head? == some newline then
    some digest
  else
    none

def matchesDigest (entry computedDigest : List UInt8) : Bool :=
  scanHeader entry == some computedDigest

theorem validDigest_iff {digest : List UInt8} :
    validDigest digest = true ↔ digest.length = 64 ∧ ∀ byte ∈ digest,
      (0x30 ≤ byte ∧ byte ≤ 0x39) ∨ (0x61 ≤ byte ∧ byte ≤ 0x66) := by
  simp [validDigest, digestLength, isLowerHex]

theorem headerSize_eq : headerSize = 74 := by decide

theorem scanHeader_take_headerSize (entry : List UInt8) :
    scanHeader (entry.take headerSize) = scanHeader entry := by
  have magicFits : min magic.length headerSize = magic.length := by
    apply Nat.min_eq_left
    unfold headerSize
    omega
  have restSize : headerSize - magic.length = digestLength + 1 := by
    unfold headerSize
    omega
  simp only [scanHeader, List.take_take, magicFits, List.drop_take, restSize,
    Nat.min_eq_left (Nat.le_succ digestLength)]
  simp [List.head?_take, Nat.add_sub_cancel_left]

theorem encodeHeader_length {digest : List UInt8} (valid : validDigest digest = true) :
    (encodeHeader digest).length = headerSize := by
  have size := (validDigest_iff.mp valid).1
  simp [encodeHeader, headerSize, digestLength, size]

theorem drop_encodedHeader {digest payload : List UInt8}
    (valid : validDigest digest = true) :
    (encodeHeader digest ++ payload).drop headerSize = payload :=
  List.drop_left' (encodeHeader_length valid)

private theorem scanHeader_encoded {digest payload : List UInt8}
    (valid : validDigest digest = true) :
    scanHeader (encodeHeader digest ++ payload) = some digest := by
  have size : digest.length = digestLength := (validDigest_iff.mp valid).1
  have encoded : encodeHeader digest ++ payload = magic ++ (digest ++ (newline :: payload)) := by
    simp [encodeHeader, List.append_assoc]
  rw [encoded]
  simp only [scanHeader, List.take_left, List.drop_left]
  rw [List.take_left' size, List.drop_left' size]
  simp [valid]

theorem scanHeader_iff {entry digest : List UInt8} :
    scanHeader entry = some digest ↔
      validDigest digest = true ∧ ∃ payload, entry = encodeHeader digest ++ payload := by
  constructor
  · intro scanned
    unfold scanHeader at scanned
    dsimp only at scanned
    split at scanned
    next accepted =>
      simp only [Bool.and_eq_true, beq_iff_eq] at accepted
      obtain ⟨⟨magicEq, valid⟩, separator⟩ := accepted
      simp only [Option.some.injEq] at scanned
      subst digest
      refine ⟨valid, (entry.drop magic.length).drop (digestLength + 1), ?_⟩
      have rest := List.take_append_drop digestLength (entry.drop magic.length)
      have entryParts := List.take_append_drop magic.length entry
      have suffix : (entry.drop magic.length).drop digestLength =
          newline :: (entry.drop magic.length).drop (digestLength + 1) := by
        cases h : List.drop digestLength (List.drop magic.length entry) with
        | nil => simp [h] at separator
        | cons byte tail =>
          have first : byte = newline := by simpa [h] using separator
          have tailEq : (entry.drop magic.length).drop (digestLength + 1) = tail := by
            rw [← List.drop_drop, h]
            rfl
          simp [first, tailEq]
      rw [magicEq, ← rest, suffix] at entryParts
      simpa [encodeHeader, List.append_assoc] using entryParts.symm
    next => contradiction
  · rintro ⟨valid, payload, rfl⟩
    exact scanHeader_encoded valid

theorem matchesDigest_iff {entry computedDigest : List UInt8} :
    matchesDigest entry computedDigest = true ↔
      validDigest computedDigest = true ∧
        ∃ payload, entry = encodeHeader computedDigest ++ payload := by
  simpa [matchesDigest] using (scanHeader_iff (entry := entry) (digest := computedDigest))

theorem acceptsExactlyMatchingPayload (sha256Hex : List UInt8 → List UInt8)
    {digest payload : List UInt8} (valid : validDigest digest = true) :
    matchesDigest (encodeHeader digest ++ payload) (sha256Hex payload) = true ↔
      digest = sha256Hex payload := by
  simp [matchesDigest, scanHeader_encoded valid]

theorem matchesPayload_iff (sha256Hex : List UInt8 → List UInt8) {entry : List UInt8} :
    matchesDigest entry (sha256Hex (entry.drop headerSize)) = true ↔
      ∃ payload, validDigest (sha256Hex payload) = true ∧
        entry = encodeHeader (sha256Hex payload) ++ payload := by
  constructor
  · intro accepted
    obtain ⟨valid, payload, layout⟩ := matchesDigest_iff.mp accepted
    have boundary : entry.drop headerSize = payload := by
      rw [layout] at ⊢
      exact drop_encodedHeader valid
    rw [boundary] at valid layout
    exact ⟨payload, valid, layout⟩
  · rintro ⟨payload, valid, rfl⟩
    rw [drop_encodedHeader valid]
    exact (acceptsExactlyMatchingPayload sha256Hex valid).mpr rfl

end ParserProofs.ContentAddressedEntryHeader
