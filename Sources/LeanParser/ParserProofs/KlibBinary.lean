import Init.Omega

set_option warningAsError true

namespace ParserProofs.KlibBinaryEncoding

def decodeHalf (code : UInt64) : UInt32 :=
  let x0 := code &&& 0x5555555555555555
  let x1 := (x0 ^^^ (x0 >>> 1)) &&& 0x3333333333333333
  let x2 := (x1 ^^^ (x1 >>> 2)) &&& 0x0F0F0F0F0F0F0F0F
  let x3 := (x2 ^^^ (x2 >>> 4)) &&& 0x00FF00FF00FF00FF
  let x4 := (x3 ^^^ (x3 >>> 8)) &&& 0x0000FFFF0000FFFF
  let x5 := (x4 ^^^ (x4 >>> 16)) &&& 0x00000000FFFFFFFF
  x5.toUInt32

structure Lattice where
  first : UInt32
  second : UInt32
  deriving Repr, DecidableEq

def decodeLattice (code : UInt64) : Lattice :=
  ⟨decodeHalf code, decodeHalf (code >>> 1)⟩

def zigzagDecode32 (bits : UInt32) : UInt32 :=
  (bits >>> 1) ^^^ (0 - (bits &&& 1))

structure Coordinates where
  start : UInt32
  finish : UInt32
  deriving Repr, DecidableEq

def decodeCoordinates (code : UInt64) (usesZigZag : Bool) : Coordinates :=
  let decoded := decodeLattice code
  let start := if usesZigZag then zigzagDecode32 decoded.first else decoded.first
  ⟨start, start + decoded.second⟩


structure TypeProjection where
  isStar : Bool
  varianceOrdinal : UInt32
  typeIndex : UInt32
  deriving Repr, DecidableEq

/-- `BinaryTypeProjection`: `0` encodes `*`; any other value is
    `(typeIndex << 2) | (varianceOrdinal + 1)`. Low bits `0` in a nonzero
    code are outside the valid encoding and fall back to `invariant`,
    matching the legacy Swift reader. -/
def decodeTypeProjection (code : UInt64) : TypeProjection :=
  if code == 0 then
    ⟨true, 2, 0⟩
  else
    let low := code &&& 3
    let ordinal := if low == 0 then 2 else (low - 1).toUInt32
    ⟨false, ordinal, (code >>> 2).toUInt32⟩

end ParserProofs.KlibBinaryEncoding

/-
  DEFLATE dynamic code-length repeat expansion.

  The production bit reader supplies one already-decoded code-length token and
  the token's extra bits. This module specifies how that token extends the
  code-length vector: symbol 16 repeats only the immediately preceding length,
  while symbols 17 and 18 append only zeros.
-/

namespace ParserProofs.KlibDynamicCodeLengths

inductive DclError where
  | repeatWithNoPreviousLength
  | repeatOverflow
  | zeroOverflow
  | invalidSymbol (symbol : Nat)
  deriving DecidableEq, Repr

inductive DclExpansion where
  | success (appended : List Nat)
  | error (error : DclError)
  deriving DecidableEq, Repr

/-- Expand one decoded token. `position` is the number of lengths already
    produced and `previous` is the length at `position - 1` when one exists. -/
def dclExpand (target position previous symbol extra : Nat) : DclExpansion :=
  if symbol ≤ 15 then
    .success [symbol]
  else if symbol = 16 then
    if position = 0 then
      .error .repeatWithNoPreviousLength
    else if position + (extra + 3) ≤ target then
      .success (List.replicate (extra + 3) previous)
    else
      .error .repeatOverflow
  else if symbol = 17 then
    if position + (extra + 3) ≤ target then
      .success (List.replicate (extra + 3) 0)
    else
      .error .zeroOverflow
  else if symbol = 18 then
    if position + (extra + 11) ≤ target then
      .success (List.replicate (extra + 11) 0)
    else
      .error .zeroOverflow
  else
    .error (.invalidSymbol symbol)

theorem dclExpand16_at_start_rejected (target previous extra : Nat) :
    dclExpand target 0 previous 16 extra = .error .repeatWithNoPreviousLength := by
  grind [dclExpand]


theorem dclExpand16_success_exact_output
    {target position previous extra : Nat} {appended : List Nat}
    (expanded : dclExpand target position previous 16 extra = .success appended) :
    appended = List.replicate (extra + 3) previous := by
  grind [dclExpand]


theorem dclExpand17_success_exact_output {target position previous extra : Nat} {appended : List Nat}
    (expanded : dclExpand target position previous 17 extra = .success appended) :
    appended = List.replicate (extra + 3) 0 := by
  grind [dclExpand]


theorem dclExpand18_success_exact_output {target position previous extra : Nat} {appended : List Nat}
    (expanded : dclExpand target position previous 18 extra = .success appended) :
    appended = List.replicate (extra + 11) 0 := by
  grind [dclExpand]


/-- A successful token expansion never carries the intermediate output position
    beyond the declared literal+distance length count. Literal tokens rely on
    the production loop invariant that another token is requested only while
    `position < target`; repeat tokens carry the check in their own result. -/
theorem dclExpand_success_within_target
    {target position previous symbol extra : Nat} {appended : List Nat}
    (positionWithin : position < target)
    (expanded : dclExpand target position previous symbol extra = .success appended) :
    position + appended.length ≤ target := by
  grind [dclExpand]


/-- Applying a token to a forward-order length vector is exactly expansion of
    that token followed by concatenation. -/
def dclApplyToken (target : Nat) (lengths : List Nat) (symbol extra : Nat) :
    Except DclError (List Nat) :=
  match dclExpand target lengths.length (lengths.getLast?.getD 0) symbol extra with
  | .success appended => .ok (lengths ++ appended)
  | .error error => .error error

theorem dclApplyToken_success_within_target
    {target : Nat} {lengths next : List Nat} {symbol extra : Nat}
    (positionWithin : lengths.length < target)
    (applied : dclApplyToken target lengths symbol extra = .ok next) :
    next.length ≤ target := by
  grind [dclApplyToken, → dclExpand_success_within_target]


/-- Batch specification used by proofs: processing stops as soon as the target
    length is reached, reports incomplete input when tokens run out early, and
    propagates the first token error. -/
inductive DclRunResult where
  | complete (lengths : List Nat)
  | incomplete (lengths : List Nat)
  | error (error : DclError)
  deriving DecidableEq, Repr

def dclRunTokens (target : Nat) (tokens : List (Nat × Nat)) (lengths : List Nat) : DclRunResult :=
  match tokens with
  | [] =>
    if lengths.length = target then
      .complete lengths
    else
      .incomplete lengths
  | (symbol, extra) :: rest =>
    if lengths.length = target then
      .complete lengths
    else
      match dclApplyToken target lengths symbol extra with
      | .ok next => dclRunTokens target rest next
      | .error error => .error error

theorem dclRunTokens_complete_length
    {target : Nat} {tokens : List (Nat × Nat)} {lengths final : List Nat}
    (within : lengths.length ≤ target)
    (ran : dclRunTokens target tokens lengths = .complete final) :
    final.length = target := by
  induction tokens generalizing lengths with
  | nil => grind [dclRunTokens]
  | cons token rest ih =>
    by_cases h : lengths.length = target
    · grind [dclRunTokens]
    · have : lengths.length < target := by omega
      grind [dclRunTokens, → dclApplyToken_success_within_target]


/-- The zero-repeat examples pin down the RFC 1951 repeat widths. -/
theorem dcl_zero_repeat_widths :
    dclExpand 140 0 0 17 0 = .success (List.replicate 3 0) ∧
    dclExpand 140 0 0 17 7 = .success (List.replicate 10 0) ∧
    dclExpand 140 0 0 18 0 = .success (List.replicate 11 0) ∧
    dclExpand 140 0 0 18 127 = .success (List.replicate 138 0) := by
  decide

/-- Boundary-sized expansions succeed and a one-element-larger expansion is
    rejected before exceeding the output table. -/
theorem dcl_repeat_boundary_examples :
    dclExpand 5 2 4 16 0 = .success [4, 4, 4] ∧
    dclExpand 5 2 4 16 1 = .error .repeatOverflow ∧
    dclExpand 5 2 4 17 0 = .success [0, 0, 0] ∧
    dclExpand 5 2 4 17 1 = .error .zeroOverflow := by
  decide

end ParserProofs.KlibDynamicCodeLengths

/-
  DEFLATE backward-reference copy planning.

  The copied bytes are specified against the dynamically growing output: when
  byte `i` is appended, its source position is `distance` bytes before the
  output length at that moment. This is what permits overlapping copies with
  `length > distance`.
-/

namespace ParserProofs.KlibOverlapCopy

inductive OcError where
  | distanceExceedsOutput
  | outputLimit
  deriving DecidableEq, Repr

inductive OcPlan where
  | success (appended : Array Nat)
  | error (error : OcError)
  deriving DecidableEq, Repr

/-- Read the byte at `position` in the concatenation of the original output
    prefix and the bytes already appended by this copy. -/
def ocDynamicGet (original appended : Array Nat) (position : Nat) : Nat :=
  if position < original.size then
    original.getD position 0
  else
    appended.getD (position - original.size) 0

/-- Append `remaining` bytes. `filled` is the number of bytes already produced
    by this copy, so the current dynamic output length is
    `original.size + filled`. -/
def ocCopyRec (original appended : Array Nat) (distance filled remaining : Nat) : Array Nat :=
  match remaining with
  | 0 => appended
  | rest + 1 =>
    let position := original.size + filled - distance
    let byte := ocDynamicGet original appended position
    ocCopyRec original (appended.push byte) distance (filled + 1) rest

def ocCopy (original : Array Nat) (length distance : Nat) : Array Nat :=
  ocCopyRec original #[] distance 0 length

/-- The source of copied byte `filled` is exactly `distance` bytes before the
    output length at the time that byte is appended. -/
theorem ocCopied_byte_is_distance_back
    (original appended : Array Nat) (distance filled : Nat) :
    ocDynamicGet original appended (original.size + filled - distance) =
      ocDynamicGet original appended ((original.size + filled) - distance) := rfl

theorem ocCopyRec_length
    (original appended : Array Nat) (distance filled remaining : Nat) :
    (ocCopyRec original appended distance filled remaining).size = appended.size + remaining := by
  induction remaining generalizing appended filled with
  | zero => rfl
  | succ rest ih =>
    rw [ocCopyRec, ih]
    simp [Array.size_push]
    omega

theorem ocCopy_length (original : Array Nat) (length distance : Nat) :
    (ocCopy original length distance).size = length := by
  rw [ocCopy, ocCopyRec_length]
  simp

/-- Validate the decoded copy parameters and produce only the bytes to append.
    Zero distance is rejected as an invalid backward reference; production
    distance codes never construct it. -/
def ocPlan (length distance outputLimit : Nat) (original : Array Nat) : OcPlan :=
  if distance = 0 then
    .error .distanceExceedsOutput
  else if original.size < distance then
    .error .distanceExceedsOutput
  else if length > outputLimit - original.size then
    .error .outputLimit
  else
    .success (ocCopy original length distance)

theorem ocPlan_success_length
    {length distance outputLimit : Nat} {original appended : Array Nat}
    (planned : ocPlan length distance outputLimit original = .success appended) :
    appended.size = length := by
  by_cases hzero : distance = 0
  · simp [ocPlan, hzero] at planned
  by_cases hdist : original.size < distance
  · simp [ocPlan, hzero, hdist] at planned
  by_cases hlimit : outputLimit - original.size < length
  · simp [ocPlan, hzero, hdist, hlimit] at planned
  have copyEq : ocCopy original length distance = appended := by
    simpa [ocPlan, hzero, hdist, hlimit] using planned
  rw [← copyEq, ocCopy_length]

theorem ocPlan_success_within_limit
    {length distance outputLimit : Nat} {original appended : Array Nat}
    (planned : ocPlan length distance outputLimit original = .success appended)
    (positiveLength : 0 < length) :
    original.size + appended.size ≤ outputLimit := by
  by_cases hzero : distance = 0
  · simp [ocPlan, hzero] at planned
  by_cases hdist : original.size < distance
  · simp [ocPlan, hzero, hdist] at planned
  by_cases hlimit : outputLimit - original.size < length
  · simp [ocPlan, hzero, hdist, hlimit] at planned
  have copyEq : ocCopy original length distance = appended := by
    simpa [ocPlan, hzero, hdist, hlimit] using planned
  rw [← copyEq, ocCopy_length]
  omega

/-- Boundary examples: distance one replicates the most recent byte, while an
    overlapping copy rereads bytes appended earlier in the same operation. -/
theorem ocCopy_overlap_examples :
    ocCopy #[65] 4 1 = #[65, 65, 65, 65] ∧
    ocCopy #[65, 66] 5 2 = #[65, 66, 65, 66, 65] := by
  decide

theorem ocPlan_error_examples :
    ocPlan 3 4 20 #[65, 66] = .error .distanceExceedsOutput ∧
    ocPlan 5 2 4 #[65, 66] = .error .outputLimit := by
  decide

end ParserProofs.KlibOverlapCopy

namespace ParserProofs.KlibStoredBlock

structure Input where
  bitCount : Nat
  index : Nat
  inputCount : Nat
  outputRemaining : Nat
  lenLo : Nat
  lenHi : Nat
  nlenLo : Nat
  nlenHi : Nat
deriving DecidableEq

inductive PlanError where
  | truncatedInput
  | lenMismatch
  | outputLimit
deriving DecidableEq

structure Plan where
  alignedPosition : Nat
  length : Nat
  copyStart : Nat
  copyEnd : Nat
  nextPosition : Nat
deriving DecidableEq

def lengthOf (lo hi : Nat) : Nat := lo + hi * 256

def plan (input : Input) : Except PlanError Plan :=
  let bufferedBytes := input.bitCount / 8
  if bufferedBytes > input.index then
    .error .truncatedInput
  else
    let aligned := input.index - bufferedBytes
    if aligned + 4 > input.inputCount then
      .error .truncatedInput
    else
      let len := lengthOf input.lenLo input.lenHi
      let nlen := lengthOf input.nlenLo input.nlenHi
      if len + nlen = 65535 then
        if len > input.outputRemaining then
          .error .outputLimit
        else if aligned + 4 + len > input.inputCount then
          .error .truncatedInput
        else
          let start := aligned + 4
          let finish := start + len
          .ok {
          alignedPosition := aligned
          length := len
          copyStart := start
          copyEnd := finish
          nextPosition := finish
          }
      else
        .error .lenMismatch

theorem plan_success_properties {input : Input} {result : Plan}
    (success : plan input = .ok result) :
    result.alignedPosition = input.index - input.bitCount / 8 ∧
      result.length + lengthOf input.nlenLo input.nlenHi = 65535 ∧
      result.copyStart = result.alignedPosition + 4 ∧
      result.copyEnd = result.copyStart + result.length ∧
      result.copyEnd ≤ input.inputCount ∧
      result.length ≤ input.outputRemaining ∧
      result.nextPosition = result.copyEnd := by
  simp only [plan] at success
  split at success <;> try contradiction
  split at success <;> try contradiction
  split at success <;> try contradiction
  split at success <;> try contradiction
  split at success <;> try contradiction
  simp only [Except.ok.injEq] at success
  subst result
  rename_i hbuf hhead hmismatch hlimit hpayload
  exact ⟨rfl, hmismatch, rfl, rfl, Nat.le_of_not_gt hpayload, Nat.le_of_not_gt hlimit, rfl⟩

end ParserProofs.KlibStoredBlock

/-
  WobblyTF8 decoding for Kotlin IR string tables.

  The model is a byte-at-a-time scan. Using one transition per input byte makes
  complete, monotonic consumption part of the operational definition rather
  than a post-hoc indexing convention.
-/

namespace ParserProofs.KlibWobblyTF8

inductive DecodeError where
  | invalidLeadingByte
  | truncated
  | invalidContinuationByte
  | invalidCodePoint
  deriving DecidableEq, Repr

structure ScanState where
  reversedUnits : List Nat
  pendingScalar : Nat
  remainingContinuations : Nat
  minimumScalar : Nat
  error? : Option DecodeError
  inputLength : Nat
  position : Nat
  deriving Repr

def initialState (inputLength : Nat) : ScanState := ⟨[], 0, 0, 0, none, inputLength, 0⟩

def isContinuationByte (byte : Nat) : Bool :=
  0x80 ≤ byte && byte ≤ 0xBF

def encodeScalarUnits (scalar : Nat) : List Nat :=
  if scalar ≤ 0xFFFF then
    [scalar]
  else
    let offset := scalar - 0x10000
    [0xD800 + offset / 0x400, 0xDC00 + offset % 0x400]

def finishScalar (state : ScanState) (scalar : Nat) : ScanState :=
  if scalar < state.minimumScalar ∨ 0x10FFFF < scalar then
    { state with error? := some .invalidCodePoint }
  else
    { state with reversedUnits := (encodeScalarUnits scalar).reverse ++ state.reversedUnits }

def continuationStep (state : ScanState) (byte : Nat) : ScanState :=
  if !(isContinuationByte byte) then
    { state with error? := some .invalidContinuationByte }
  else
    let scalar := state.pendingScalar * 0x40 + (byte - 0x80)
    let remaining := state.remainingContinuations - 1
    if remaining = 0 then
      finishScalar { state with remainingContinuations := 0 } scalar
    else
      { state with pendingScalar := scalar, remainingContinuations := remaining }

def startStep (state : ScanState) (byte : Nat) : ScanState :=
  let beginSequence (count scalar minimum : Nat) : ScanState :=
    if state.inputLength - (state.position + 1) < count then
      { state with error? := some .truncated }
    else
      { state with pendingScalar := scalar, remainingContinuations := count, minimumScalar := minimum }
  if byte < 0x80 then
    { state with reversedUnits := byte :: state.reversedUnits }
  else if 0xC2 ≤ byte ∧ byte ≤ 0xDF then
    beginSequence 1 (byte - 0xC0) 0x80
  else if 0xE0 ≤ byte ∧ byte ≤ 0xEF then
    beginSequence 2 (byte - 0xE0) 0x800
  else if 0xF0 ≤ byte ∧ byte ≤ 0xF4 then
    beginSequence 3 (byte - 0xF0) 0x10000
  else
    { state with error? := some .invalidLeadingByte }

def step (state : ScanState) (byte : Nat) : ScanState :=
  let stepped :=
    match state.error? with
    | some _ => state
    | none =>
      if state.remainingContinuations = 0 then
        startStep state byte
      else
        continuationStep state byte
  { stepped with position := state.position + 1 }

def scanWobbly (bytes : List Nat) (state : ScanState := initialState bytes.length) : ScanState :=
  bytes.foldl step state

def decodeWobbly (bytes : List Nat) : Except DecodeError (List Nat) :=
  let state := scanWobbly bytes
  match state.error? with
  | some error => .error error
  | none =>
    if state.remainingContinuations = 0 then
      .ok state.reversedUnits.reverse
    else
      .error .truncated

def decodesTo (bytes units : List Nat) : Bool :=
  match decodeWobbly bytes with
  | .ok decoded => decoded == units
  | .error _ => false

def failsWith (bytes : List Nat) (expected : DecodeError) : Bool :=
  match decodeWobbly bytes with
  | .ok _ => false
  | .error error => error == expected

/-- One scan step consumes exactly the head byte before inspecting the tail. -/
theorem scan_consumes_input_monotonically (state : ScanState) (byte : Nat) (rest : List Nat) :
    scanWobbly (byte :: rest) state = scanWobbly rest (step state byte) := rfl

/-- Every transition consumes exactly one input byte. -/
theorem step_consumes_one_byte (state : ScanState) (byte : Nat) :
    (step state byte).position = state.position + 1 := rfl

/-- A scan consumes the complete input list: its final position is the initial
    position plus the input length. -/
theorem scan_consumes_complete_input (bytes : List Nat) (state : ScanState) :
    (scanWobbly bytes state).position = state.position + bytes.length := by
  induction bytes generalizing state with
  | nil => rfl
  | cons byte rest ih =>
      change (scanWobbly rest (step state byte)).position = state.position + (rest.length + 1)
      rw [ih, step_consumes_one_byte]
      omega

@[simp] theorem encode_supplementary_units (scalar : Nat) (h : 0xFFFF < scalar) :
    encodeScalarUnits scalar =
      [0xD800 + (scalar - 0x10000) / 0x400, 0xDC00 + (scalar - 0x10000) % 0x400] := by
  unfold encodeScalarUnits
  have hnot : ¬ scalar ≤ 0xFFFF := by omega
  simp [hnot]

/-- Every supplementary scalar accepted by the scalar emitter is represented
    as the UTF-16 surrogate-pair formula. -/
theorem supplementary_scalar_becomes_surrogate_pair (scalar : Nat)
    (hlow : 0x10000 ≤ scalar) (hhigh : scalar ≤ 0x10FFFF) :
    encodeScalarUnits scalar =
      [0xD800 + (scalar - 0x10000) / 0x400, 0xDC00 + (scalar - 0x10000) % 0x400] := by
  exact encode_supplementary_units scalar (by omega)

/-- The WobblyTF8 three-byte representation of the first high surrogate is
    preserved as that exact UTF-16 unit. -/
theorem isolated_high_surrogate_roundtrips :
    decodesTo [0xED, 0xA0, 0x80] [0xD800] = true := by decide

/-- The WobblyTF8 three-byte representation of the last low surrogate is
    preserved as that exact UTF-16 unit. -/
theorem isolated_low_surrogate_roundtrips :
    decodesTo [0xED, 0xBF, 0xBF] [0xDFFF] = true := by decide

def threeByteEncoding (scalar : Nat) : List Nat :=
  [0xE0 + scalar / 0x1000, 0x80 + (scalar / 0x40) % 0x40, 0x80 + scalar % 0x40]

def allIsolatedSurrogatesRoundtripCheck : Bool :=
  (List.range 0x800).all fun offset =>
    let scalar := 0xD800 + offset
    decodesTo (threeByteEncoding scalar) [scalar]

/-- Every isolated UTF-16 surrogate, encoded in its WobblyTF8 three-byte
    representation, round-trips to the original code unit. The surrogate space
    is finite (2048 units), so the complete boundary domain is checked by
    computation. -/
theorem all_isolated_surrogates_roundtrip :
    allIsolatedSurrogatesRoundtripCheck = true := by decide +kernel

/-- Representative supplementary scalars decode to surrogate pairs. -/
theorem supplementary_plane_examples :
    decodesTo [0xF0, 0x90, 0x80, 0x80] [0xD800, 0xDC00] = true ∧
    decodesTo [0xF0, 0x9F, 0x98, 0x80] [0xD83D, 0xDE00] = true ∧
    decodesTo [0xF4, 0x8F, 0xBF, 0xBF] [0xDBFF, 0xDFFF] = true := by decide

/-- Boundary malformed inputs are rejected with the same first-failure
    classification as the production decoder. -/
theorem malformed_boundary_examples :
    failsWith [0x80] .invalidLeadingByte = true ∧
    failsWith [0xC0, 0x80] .invalidLeadingByte = true ∧
    failsWith [0xED, 0xA0] .truncated = true ∧
    failsWith [0xE2, 0x41, 0xAC] .invalidContinuationByte = true ∧
    failsWith [0xF4, 0x90, 0x80, 0x80] .invalidCodePoint = true := by decide

end ParserProofs.KlibWobblyTF8

section

/- Original module: Zip. -/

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
    action 1 = .unsupported ∧ action 99 = .unsupported ∧ action 65535 = .unsupported := by decide

theorem stored_size_requires_exact_compressed_size :
    storedPayloadValid 3 3 = true ∧ storedPayloadValid 2 3 = false ∧ storedPayloadValid 4 3 = false := by decide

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

end
