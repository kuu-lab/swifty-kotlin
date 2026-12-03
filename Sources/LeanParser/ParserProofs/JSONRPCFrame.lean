set_option warningAsError true

namespace ParserProofs.JSONRPCFrame

def carriageReturn : UInt8 := 13
def lineFeed : UInt8 := 10
def swiftIntMax : Nat := 9223372036854775807
def swiftIntMaxInt : Int := 9223372036854775807

structure ByteInput where
  size : Nat
  read : Nat → UInt8

def ByteInput.ofArray (bytes : ByteArray) : ByteInput :=
  ⟨bytes.size, fun index => bytes[index]!⟩

inductive FrameAction where
  | needMoreHeader
  | terminate
  | dropHeader
  | discardFrame
  | needBody
  | consumeFrame
  deriving DecidableEq, Repr

structure FramePlan where
  action : FrameAction
  first : Nat
  second : Nat
  third : Nat
  deriving DecidableEq, Repr

def needMoreHeaderPlan : FramePlan := ⟨.needMoreHeader, 0, 0, 0⟩
def terminatePlan (reason : Nat) : FramePlan := ⟨.terminate, reason, 0, 0⟩
def dropHeaderPlan (bytes : Nat) : FramePlan := ⟨.dropHeader, bytes, 0, 0⟩
def discardFramePlan (headerBytes bodyBytes : Nat) : FramePlan := ⟨.discardFrame, headerBytes, bodyBytes, 0⟩
def needBodyPlan (totalNeeded bodyStart contentLength : Nat) : FramePlan :=
  ⟨.needBody, totalNeeded, bodyStart, contentLength⟩
def consumeFramePlan (bodyStart contentLength totalNeeded : Nat) : FramePlan :=
  ⟨.consumeFrame, bodyStart, contentLength, totalNeeded⟩

def readByte (bytes : ByteInput) (index : Nat) : Option UInt8 :=
  if index < bytes.size then some (bytes.read index) else none

def byteIs (bytes : ByteInput) (index : Nat) (expected : UInt8) : Bool :=
  readByte bytes index == some expected

def byteAtIsLineBreak (bytes : ByteInput) (index : Nat) : Bool :=
  byteIs bytes index carriageReturn || byteIs bytes index lineFeed

def byteSeq2 (bytes : ByteInput) (index : Nat) (first second : UInt8) : Bool :=
  byteIs bytes index first && byteIs bytes (index + 1) second

def byteSeq3 (bytes : ByteInput) (index : Nat) (first second third : UInt8) : Bool :=
  byteIs bytes index first && byteIs bytes (index + 1) second && byteIs bytes (index + 2) third

/-- Width of a Unicode White_Space scalar which Foundation places in `.whitespaces`.
    Line/paragraph separators and ASCII control characters are not in that set. -/
def unicodeWhitespaceWidthAt (bytes : ByteInput) (index : Nat) : Nat :=
  if byteIs bytes index 32 || byteIs bytes index 9 then 1
  else if byteSeq2 bytes index 0xC2 0xA0 then 2
  else if byteSeq3 bytes index 0xE1 0x9A 0x80 then 3
  else if byteSeq3 bytes index 0xE2 0x80 0x80 then 3
  else if byteSeq3 bytes index 0xE2 0x80 0x81 then 3
  else if byteSeq3 bytes index 0xE2 0x80 0x82 then 3
  else if byteSeq3 bytes index 0xE2 0x80 0x83 then 3
  else if byteSeq3 bytes index 0xE2 0x80 0x84 then 3
  else if byteSeq3 bytes index 0xE2 0x80 0x85 then 3
  else if byteSeq3 bytes index 0xE2 0x80 0x86 then 3
  else if byteSeq3 bytes index 0xE2 0x80 0x87 then 3
  else if byteSeq3 bytes index 0xE2 0x80 0x88 then 3
  else if byteSeq3 bytes index 0xE2 0x80 0x89 then 3
  else if byteSeq3 bytes index 0xE2 0x80 0x8A then 3
  else if byteSeq3 bytes index 0xE2 0x80 0xAF then 3
  else if byteSeq3 bytes index 0xE2 0x81 0x9F then 3
  else if byteSeq3 bytes index 0xE3 0x80 0x80 then 3
  else 0

/-- Width of a whitespace scalar ending at `finish`, or zero. -/
def unicodeWhitespaceWidthBefore (bytes : ByteInput) (start finish : Nat) : Nat :=
  if start + 3 ≤ finish &&
      unicodeWhitespaceWidthAt bytes (finish - 3) == 3 then 3
  else if start + 2 ≤ finish &&
      unicodeWhitespaceWidthAt bytes (finish - 2) == 2 then 2
  else if start < finish &&
      (byteIs bytes (finish - 1) 32 || byteIs bytes (finish - 1) 9) then 1
  else 0

def isHeaderTerminatorAt (bytes : ByteInput) (index : Nat) : Bool :=
  byteIs bytes index carriageReturn &&
    byteIs bytes (index + 1) lineFeed &&
    byteIs bytes (index + 2) carriageReturn &&
    byteIs bytes (index + 3) lineFeed

def findHeaderTerminatorFrom (bytes : ByteInput) (index : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if index + 4 ≤ bytes.size then
      if isHeaderTerminatorAt bytes index then
        some index
      else
        findHeaderTerminatorFrom bytes (index + 1) fuel
    else
      none

def findHeaderTerminator (bytes : ByteInput) : Option Nat :=
  findHeaderTerminatorFrom bytes 0 (bytes.size + 1)

theorem findHeaderTerminatorFrom_sound (bytes : ByteInput) (index fuel offset : Nat)
    (found : findHeaderTerminatorFrom bytes index fuel = some offset) :
    isHeaderTerminatorAt bytes offset = true := by
  induction fuel generalizing index with
  | zero => simp [findHeaderTerminatorFrom] at found
  | succ fuel ih =>
    unfold findHeaderTerminatorFrom at found
    by_cases inRange : index + 4 ≤ bytes.size
    · simp [inRange] at found
      by_cases hit : isHeaderTerminatorAt bytes index = true
      · simp [hit] at found
        subst found
        exact hit
      · have notHit : isHeaderTerminatorAt bytes index = false := by
          cases h : isHeaderTerminatorAt bytes index with
          | false => rfl
          | true => exact False.elim (hit h)
        simp [notHit] at found
        exact ih (index + 1) found
    · simp [inRange] at found

theorem findHeaderTerminator_sound (bytes : ByteInput) (offset : Nat)
    (found : findHeaderTerminator bytes = some offset) :
    isHeaderTerminatorAt bytes offset = true := by
  exact findHeaderTerminatorFrom_sound bytes 0 (bytes.size + 1) offset found

theorem findHeaderTerminatorFrom_first (bytes : ByteInput) (index fuel offset : Nat)
    (found : findHeaderTerminatorFrom bytes index fuel = some offset) :
    ∀ candidate, index ≤ candidate → candidate < offset →
      isHeaderTerminatorAt bytes candidate = false := by
  induction fuel generalizing index with
  | zero => simp [findHeaderTerminatorFrom] at found
  | succ fuel ih =>
    unfold findHeaderTerminatorFrom at found
    by_cases inRange : index + 4 ≤ bytes.size
    · simp [inRange] at found
      by_cases hit : isHeaderTerminatorAt bytes index = true
      · simp [hit] at found
        subst found
        intro candidate lower upper
        exfalso
        omega
      · have notHit : isHeaderTerminatorAt bytes index = false := by
          cases h : isHeaderTerminatorAt bytes index with
          | false => rfl
          | true => exact False.elim (hit h)
        simp [notHit] at found
        intro candidate lower upper
        by_cases atCurrent : candidate = index
        · simpa [atCurrent] using notHit
        · exact ih (index + 1) found candidate (by omega) upper
    · simp [inRange] at found

theorem findHeaderTerminator_isFirst (bytes : ByteInput) (offset : Nat)
    (found : findHeaderTerminator bytes = some offset) :
    ∀ candidate, candidate < offset → isHeaderTerminatorAt bytes candidate = false := by
  intro candidate beforeOffset
  exact findHeaderTerminatorFrom_first bytes 0 (bytes.size + 1) offset found
    candidate (Nat.zero_le candidate) beforeOffset

def scanLineEnd (bytes : ByteInput) (finish pos : Nat) : Nat → Nat
  | 0 => pos
  | fuel + 1 =>
    if pos < finish && !byteAtIsLineBreak bytes pos then
      scanLineEnd bytes finish (pos + 1) fuel
    else
      pos

def trimStart (bytes : ByteInput) (start finish : Nat) : Nat → Nat
  | 0 => start
  | fuel + 1 =>
    let width := unicodeWhitespaceWidthAt bytes start
    if start < finish && width != 0 && start + width ≤ finish then
      trimStart bytes (start + width) finish fuel
    else
      start

def trimEnd (bytes : ByteInput) (start finish : Nat) : Nat → Nat
  | 0 => finish
  | fuel + 1 =>
    let width := unicodeWhitespaceWidthBefore bytes start finish
    if start < finish && width != 0 then
      trimEnd bytes start (finish - width) fuel
    else
      finish

def findColon (bytes : ByteInput) (pos finish : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if pos < finish then
      if byteIs bytes pos 58 then
        some pos
      else
        findColon bytes (pos + 1) finish fuel
    else
      none

def lowerASCII (byte : UInt8) : UInt8 :=
  if 65 ≤ byte && byte ≤ 90 then byte + 32 else byte

def contentLengthName : List UInt8 :=
  [99, 111, 110, 116, 101, 110, 116, 45, 108, 101, 110, 103, 116, 104]

def matchesLoweredName (bytes : ByteInput) (pos : Nat) : List UInt8 → Bool
  | [] => true
  | expected :: rest =>
    match readByte bytes pos with
    | some actual => lowerASCII actual == expected && matchesLoweredName bytes (pos + 1) rest
    | none => false

def contentLengthNameMatches (bytes : ByteInput) (start finish : Nat) : Bool :=
  let trimmedStart := trimStart bytes start finish (finish - start + 1)
  let trimmedEnd := trimEnd bytes trimmedStart finish (finish - trimmedStart + 1)
  trimmedEnd - trimmedStart == contentLengthName.length &&
    matchesLoweredName bytes trimmedStart contentLengthName

inductive DigitScan where
  | invalid
  | overflow
  | value (digits : Nat)
  deriving DecidableEq, Repr

def digitValue (byte : UInt8) : Option Nat :=
  if 48 ≤ byte && byte ≤ 57 then some (byte.toNat - 48) else none

def scanDigits (bytes : ByteInput) (pos finish acc limit : Nat) : Nat → DigitScan
  | 0 => .value acc
  | fuel + 1 =>
    if pos < finish then
      match readByte bytes pos with
      | some byte =>
        match digitValue byte with
        | some digit =>
          let next := acc * 10 + digit
          if next > limit then .overflow else scanDigits bytes (pos + 1) finish next limit fuel
        | none => .invalid
      | none => .invalid
    else
      .value acc

inductive LengthScan where
  | missing
  | invalid
  | negative
  | value (length : Nat)
  deriving DecidableEq, Repr

def parseLengthValue (bytes : ByteInput) (start finish : Nat) : LengthScan :=
  let trimmedStart := trimStart bytes start finish (finish - start + 1)
  let trimmedEnd := trimEnd bytes trimmedStart finish (finish - trimmedStart + 1)
  if trimmedStart ≥ trimmedEnd then
    .invalid
  else
    let (negative, digitStart, limit) :=
      if byteIs bytes trimmedStart 43 then
        (false, trimmedStart + 1, swiftIntMax)
      else if byteIs bytes trimmedStart 45 then
        (true, trimmedStart + 1, swiftIntMax + 1)
      else
        (false, trimmedStart, swiftIntMax)
    if digitStart ≥ trimmedEnd then
      .invalid
    else
      match scanDigits bytes digitStart trimmedEnd 0 limit (trimmedEnd - digitStart + 1) with
      | .invalid | .overflow => .invalid
      | .value magnitude =>
        if negative && magnitude != 0 then .negative else .value magnitude

inductive HeaderLineScan where
  | notContentLength
  | result (scan : LengthScan)
  deriving DecidableEq, Repr

def scanHeaderLine (bytes : ByteInput) (start finish : Nat) : HeaderLineScan :=
  match findColon bytes start finish (finish - start + 1) with
  | none => .notContentLength
  | some colon =>
    if start < colon && colon + 1 < finish && contentLengthNameMatches bytes start colon then
      .result (parseLengthValue bytes (colon + 1) finish)
    else
      .notContentLength

def scanHeaderLines (bytes : ByteInput) (finish pos : Nat) : Nat → LengthScan
  | 0 => .missing
  | fuel + 1 =>
    if pos < finish then
      if byteAtIsLineBreak bytes pos then
        scanHeaderLines bytes finish (pos + 1) fuel
      else
        let lineEnd := scanLineEnd bytes finish pos (finish - pos + 1)
        match scanHeaderLine bytes pos lineEnd with
        | .notContentLength => scanHeaderLines bytes finish lineEnd fuel
        | .result scan => scan
    else
      .missing

def parseContentLength (bytes : ByteInput) (headerEnd : Nat) : LengthScan :=
  scanHeaderLines bytes (min headerEnd bytes.size) 0 (min headerEnd bytes.size + 1)

def bodyPlan (bytes : ByteInput) (bodyStart contentLength : Nat) (maxBody : Int) : FramePlan :=
  if Int.ofNat contentLength > maxBody then
    discardFramePlan bodyStart contentLength
  else if swiftIntMaxInt - Int.ofNat bodyStart < Int.ofNat contentLength then
    terminatePlan 2
  else
    let totalNeeded := bodyStart + contentLength
    if bytes.size < totalNeeded then
      needBodyPlan totalNeeded bodyStart contentLength
    else
      consumeFramePlan bodyStart contentLength totalNeeded

def framePlan (bytes : ByteInput) (maxBody maxHeader : Int) : FramePlan :=
  match findHeaderTerminator bytes with
  | none =>
    if Int.ofNat bytes.size > maxHeader then
      terminatePlan 1
    else
      needMoreHeaderPlan
  | some headerOffset =>
    let bodyStart := headerOffset + 4
    match parseContentLength bytes headerOffset with
    | .missing | .invalid | .negative => dropHeaderPlan bodyStart
    | .value contentLength => bodyPlan bytes bodyStart contentLength maxBody

theorem oversizedFrameDiscardsHeaderThenBody (bytes : ByteInput) (bodyStart contentLength : Nat)
    (maxBody : Int) (oversized : Int.ofNat contentLength > maxBody) :
    bodyPlan bytes bodyStart contentLength maxBody = discardFramePlan bodyStart contentLength := by
  unfold bodyPlan
  rw [if_pos oversized]

theorem overflowingFrameTerminates (bytes : ByteInput) (bodyStart contentLength : Nat)
    (maxBody : Int)
    (notOversized : ¬ Int.ofNat contentLength > maxBody)
    (overflow : swiftIntMaxInt - Int.ofNat bodyStart < Int.ofNat contentLength) :
    bodyPlan bytes bodyStart contentLength maxBody = terminatePlan 2 := by
  unfold bodyPlan
  rw [if_neg notOversized, if_pos overflow]

theorem consumedFrameUsesExactTotal (bytes : ByteInput) (bodyStart contentLength : Nat)
    (maxBody : Int)
    (notOversized : ¬ Int.ofNat contentLength > maxBody)
    (noOverflow : ¬ swiftIntMaxInt - Int.ofNat bodyStart < Int.ofNat contentLength)
    (available : ¬ bytes.size < bodyStart + contentLength) :
    bodyPlan bytes bodyStart contentLength maxBody =
      consumeFramePlan bodyStart contentLength (bodyStart + contentLength) := by
  unfold bodyPlan
  rw [if_neg notOversized, if_neg noOverflow, if_neg available]

theorem needBodyPlanRequiresMissingBytes (bytes : ByteInput) (bodyStart contentLength total : Nat)
    (maxBody : Int)
    (planned : bodyPlan bytes bodyStart contentLength maxBody =
      needBodyPlan total bodyStart contentLength) :
    total = bodyStart + contentLength ∧ bytes.size < total := by
  unfold bodyPlan at planned
  by_cases oversized : Int.ofNat contentLength > maxBody
  · rw [if_pos oversized] at planned
    injection planned with actionEq _ _ _
    contradiction
  · rw [if_neg oversized] at planned
    by_cases overflow : swiftIntMaxInt - Int.ofNat bodyStart < Int.ofNat contentLength
    · rw [if_pos overflow] at planned
      injection planned with actionEq _ _ _
      contradiction
    · rw [if_neg overflow] at planned
      by_cases missing : bytes.size < bodyStart + contentLength
      · rw [if_pos missing] at planned
        injection planned with _ totalEq _ _
        constructor
        · exact totalEq.symm
        · omega
      · rw [if_neg missing] at planned
        injection planned with actionEq _ _ _
        contradiction

theorem consumePlanIsWithinInput (bytes : ByteInput) (bodyStart contentLength total : Nat)
    (maxBody : Int)
    (planned : bodyPlan bytes bodyStart contentLength maxBody =
      consumeFramePlan bodyStart contentLength total) :
    total = bodyStart + contentLength ∧ total ≤ bytes.size := by
  unfold bodyPlan at planned
  by_cases oversized : Int.ofNat contentLength > maxBody
  · rw [if_pos oversized] at planned
    injection planned with actionEq _ _ _
    contradiction
  · rw [if_neg oversized] at planned
    by_cases overflow : swiftIntMaxInt - Int.ofNat bodyStart < Int.ofNat contentLength
    · rw [if_pos overflow] at planned
      injection planned with actionEq _ _ _
      contradiction
    · rw [if_neg overflow] at planned
      by_cases missing : bytes.size < bodyStart + contentLength
      · rw [if_pos missing] at planned
        injection planned with actionEq _ _ _
        contradiction
      · rw [if_neg missing] at planned
        injection planned with _ firstEq secondEq totalEq
        constructor
        · exact totalEq.symm
        · omega

example :
    framePlan (ByteInput.ofArray "Content-Length: 2\r\n\r\n{}".toUTF8) 100 100 =
      consumeFramePlan 21 2 23 := by
  native_decide

example :
    framePlan (ByteInput.ofArray "Content-Length: -1\r\n\r\n{}".toUTF8) 100 100 =
      dropHeaderPlan 22 := by
  native_decide

example :
    framePlan (ByteInput.ofArray "Content-Length: 3\r\n\r\n{}".toUTF8) 100 100 =
      needBodyPlan 24 21 3 := by
  native_decide

example :
    parseContentLength
      (ByteInput.ofArray "Content-Length:\nContent-Length: 2".toUTF8) 33 = .value 2 := by
  native_decide

example :
    parseContentLength
      (ByteInput.ofArray "Content-Length: no\nContent-Length: 2".toUTF8) 36 = .invalid := by
  native_decide

example :
    parseContentLength
      (ByteInput.ofArray "Content-Length\u2003:\u00a02\u3000".toUTF8) 24 = .value 2 := by
  native_decide

end ParserProofs.JSONRPCFrame
