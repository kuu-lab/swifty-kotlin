set_option warningAsError true

namespace ParserProofs.XMLEntity

/-- Unicode scalar input. Values are scalar code points. -/
structure ScalarInput where
  count : Nat
  read : Nat → Nat

def ampersand : Nat := 0x26
def semicolon : Nat := 0x3B
def numberSign : Nat := 0x23
def lowercaseX : Nat := 0x78
def plusSign : Nat := 0x2B

inductive EntityStatus where
  | success
  | missingSemicolon
  | unknownEntity
  | notEntity
  deriving DecidableEq, Repr

structure EntityPlan where
  status : EntityStatus
  scalar : Nat
  next : Nat
  deriving DecidableEq, Repr

structure BodyScan where
  body : List Nat
  stop : Nat
  foundSemicolon : Bool
  deriving DecidableEq, Repr

/-- Scan at most twelve body scalars. The semicolon test intentionally runs
    before the length test, matching the legacy Swift loop condition. -/
def scanEntityBody (input : ScalarInput) (cursor : Nat) (body : List Nat) : Nat → BodyScan
  | 0 => ⟨body, cursor, false⟩
  | fuel + 1 =>
    if cursor < input.count then
      let scalar := input.read cursor
      if scalar == semicolon then
        ⟨body, cursor, true⟩
      else if body.length < 12 then
        scanEntityBody input (cursor + 1) (body ++ [scalar]) fuel
      else
        ⟨body, cursor, false⟩
    else
      ⟨body, cursor, false⟩

def asciiBytes (text : String) : List Nat :=
  text.toList.map Char.toNat

def namedEntityValue (body : List Nat) : Option Nat :=
  if body == asciiBytes "amp" then some 0x26
  else if body == asciiBytes "lt" then some 0x3C
  else if body == asciiBytes "gt" then some 0x3E
  else if body == asciiBytes "quot" then some 0x22
  else if body == asciiBytes "apos" then some 0x27
  else none

def decimalDigitValue (scalar : Nat) : Option Nat :=
  if 0x30 ≤ scalar && scalar ≤ 0x39 then some (scalar - 0x30) else none

def hexDigitValue (scalar : Nat) : Option Nat :=
  if 0x30 ≤ scalar && scalar ≤ 0x39 then some (scalar - 0x30)
  else if 0x41 ≤ scalar && scalar ≤ 0x46 then some (scalar - 0x41 + 10)
  else if 0x61 ≤ scalar && scalar ≤ 0x66 then some (scalar - 0x61 + 10)
  else none

def digitValue (radix : Nat) : Nat → Option Nat :=
  if radix == 16 then hexDigitValue else decimalDigitValue

/-- Parse ASCII digits with the same optional leading `+` accepted by
    Swift's `UInt32` string conversion. Accumulation is explicitly bounded
    so overflowing spellings are invalid rather than arbitrary-precision. -/
def parseDigits32 (radix : Nat) (accumulated : Nat) : List Nat → Option Nat
  | [] => some accumulated
  | scalar :: rest =>
    match digitValue radix scalar with
    | none => none
    | some digit =>
      if accumulated > (4294967295 - digit) / radix then
        none
      else
        parseDigits32 radix (accumulated * radix + digit) rest

def dropLeadingPlus (digits : List Nat) : List Nat :=
  match digits with
  | head :: rest => if head == plusSign then rest else digits
  | [] => []

def parseUInt32Digits (radix : Nat) (digits : List Nat) : Option Nat :=
  match dropLeadingPlus digits with
  | [] => none
  | significant => parseDigits32 radix 0 significant

/-- Numeric entity bodies. Only lowercase `#x` selects hexadecimal; `#X`
    falls through to decimal and is invalid, as in the legacy implementation. -/
def numericEntityValue (body : List Nat) : Option Nat :=
  match body with
  | head :: rest =>
    if head == numberSign then
      match rest with
      | marker :: digits =>
        if marker == lowercaseX then parseUInt32Digits 16 digits else parseUInt32Digits 10 rest
      | [] => none
    else
      none
  | [] => none

def validUnicodeScalar (value : Nat) : Bool :=
  value ≤ 0x10FFFF && !(0xD800 ≤ value && value ≤ 0xDFFF)

def numericEntityScalar (body : List Nat) : Option Nat :=
  match numericEntityValue body with
  | some value => if validUnicodeScalar value then some value else none
  | none => none

def successPlan (scalar next : Nat) : EntityPlan := ⟨.success, scalar, next⟩
def missingSemicolonPlan (next : Nat) : EntityPlan := ⟨.missingSemicolon, 0, next⟩
def unknownEntityPlan (next : Nat) : EntityPlan := ⟨.unknownEntity, 0, next⟩
def notEntityPlan (next : Nat) : EntityPlan := ⟨.notEntity, 0, next⟩

def decodeEntityBody (body : List Nat) (next : Nat) : EntityPlan :=
  match namedEntityValue body with
  | some scalar => successPlan scalar next
  | none =>
    match numericEntityScalar body with
    | some scalar => successPlan scalar next
    | none => unknownEntityPlan next

/-- Decode one entity at `start`. A successful result consumes `&` through
    the terminating semicolon; errors carry the position reached by the scan. -/
def decodeEntityAt (input : ScalarInput) (start : Nat) : EntityPlan :=
  if start < input.count && input.read start == ampersand then
    let scanned := scanEntityBody input (start + 1) [] 13
    if scanned.foundSemicolon then
      decodeEntityBody scanned.body (scanned.stop + 1)
    else
      missingSemicolonPlan scanned.stop
  else
    notEntityPlan start

/-- The entity body scan never accumulates more than the legacy cap. -/
theorem scanEntityBody_length_capped (input : ScalarInput) (cursor : Nat)
    (body : List Nat) (fuel : Nat) (h : body.length ≤ 12) :
    (scanEntityBody input cursor body fuel).body.length ≤ 12 := by
  induction fuel generalizing cursor body with
  | zero =>
      simpa [scanEntityBody] using h
  | succ fuel ih =>
      unfold scanEntityBody
      by_cases inBounds : cursor < input.count
      · simp [inBounds]
        by_cases isSemicolon : input.read cursor = semicolon
        · simp [isSemicolon, h]
        · simp [isSemicolon]
          by_cases belowCap : body.length < 12
          · simp [belowCap]
            apply ih
            simp [List.length_append]
            omega
          · simp [belowCap, h]
      · simp [inBounds, h]

theorem decodeEntity_body_capped (input : ScalarInput) (start : Nat) :
    (scanEntityBody input (start + 1) [] 13).body.length ≤ 12 := by
  exact scanEntityBody_length_capped input (start + 1) [] 13 (by simp)

/-- When the scan reports a semicolon, the stop position is in bounds and is
    exactly that semicolon. -/
theorem scanEntityBody_stop_is_semicolon (input : ScalarInput) (cursor : Nat)
    (body : List Nat) (fuel : Nat)
    (h : (scanEntityBody input cursor body fuel).foundSemicolon = true) :
    (scanEntityBody input cursor body fuel).stop < input.count ∧
      input.read (scanEntityBody input cursor body fuel).stop = semicolon := by
  induction fuel generalizing cursor body with
  | zero =>
      simp [scanEntityBody] at h
  | succ fuel ih =>
      unfold scanEntityBody at h ⊢
      by_cases inBounds : cursor < input.count
      · simp [inBounds] at h ⊢
        by_cases isSemicolon : input.read cursor = semicolon
        · simp [isSemicolon] at h ⊢
          exact inBounds
        · simp [isSemicolon] at h ⊢
          by_cases belowCap : body.length < 12
          · simp [belowCap] at h ⊢
            exact ih (cursor + 1) (body ++ [input.read cursor]) h
          · simp [belowCap] at h
      · simp [inBounds] at h

/-- Numeric decoding only succeeds for values in Unicode scalar range. -/
theorem numericEntityScalar_valid (body : List Nat) (value : Nat)
    (h : numericEntityScalar body = some value) :
    validUnicodeScalar value := by
  unfold numericEntityScalar at h
  cases parsed : numericEntityValue body with
  | none => simp [parsed] at h
  | some parsedValue =>
      simp [parsed] at h
      by_cases valid : validUnicodeScalar parsedValue
      · simp [valid] at h
        subst value
        exact valid
      · simp [valid] at h

end ParserProofs.XMLEntity
