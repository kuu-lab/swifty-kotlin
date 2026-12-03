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
    decodesTo [0xED, 0xA0, 0x80] [0xD800] = true := by native_decide

/-- The WobblyTF8 three-byte representation of the last low surrogate is
    preserved as that exact UTF-16 unit. -/
theorem isolated_low_surrogate_roundtrips :
    decodesTo [0xED, 0xBF, 0xBF] [0xDFFF] = true := by native_decide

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
    allIsolatedSurrogatesRoundtripCheck = true := by native_decide

/-- Representative supplementary scalars decode to surrogate pairs. -/
theorem supplementary_plane_examples :
    decodesTo [0xF0, 0x90, 0x80, 0x80] [0xD800, 0xDC00] = true ∧
    decodesTo [0xF0, 0x9F, 0x98, 0x80] [0xD83D, 0xDE00] = true ∧
    decodesTo [0xF4, 0x8F, 0xBF, 0xBF] [0xDBFF, 0xDFFF] = true := by native_decide

/-- Boundary malformed inputs are rejected with the same first-failure
    classification as the production decoder. -/
theorem malformed_boundary_examples :
    failsWith [0x80] .invalidLeadingByte = true ∧
    failsWith [0xC0, 0x80] .invalidLeadingByte = true ∧
    failsWith [0xED, 0xA0] .truncated = true ∧
    failsWith [0xE2, 0x41, 0xAC] .invalidContinuationByte = true ∧
    failsWith [0xF4, 0x90, 0x80, 0x80] .invalidCodePoint = true := by native_decide

end ParserProofs.KlibWobblyTF8
