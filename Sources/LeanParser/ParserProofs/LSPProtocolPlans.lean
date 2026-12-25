import Init.Data.List.Sort.Lemmas

section

namespace ParserProofs.DiagnosticJSON

private def appendEscapedScalar (acc : String) (scalar : Char) : String :=
  match scalar with
  | '"' => acc ++ "\\\""
  | '\\' => acc ++ "\\\\"
  | '\x08' => acc ++ "\\b"
  | '\x0C' => acc ++ "\\f"
  | '\n' => acc ++ "\\n"
  | '\r' => acc ++ "\\r"
  | '\t' => acc ++ "\\t"
  | _ =>
    if scalar.val < 0x20 then
      let n := scalar.toNat
      let high := Nat.digitChar (n / 16)
      let low := (Nat.digitChar (n % 16)).toUpper
      ((acc ++ "\\u00").push high).push low
    else
      acc.push scalar

def quote (text : String) : String :=
  (text.foldl appendEscapedScalar "\"").push '"'

end ParserProofs.DiagnosticJSON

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
  rw [ite_eq_left oversized]

theorem overflowingFrameTerminates (bytes : ByteInput) (bodyStart contentLength : Nat)
    (maxBody : Int)
    (notOversized : ¬ Int.ofNat contentLength > maxBody)
    (overflow : swiftIntMaxInt - Int.ofNat bodyStart < Int.ofNat contentLength) :
    bodyPlan bytes bodyStart contentLength maxBody = terminatePlan 2 := by
  unfold bodyPlan
  rw [ite_eq_right notOversized, ite_eq_left overflow]

theorem consumedFrameUsesExactTotal (bytes : ByteInput) (bodyStart contentLength : Nat)
    (maxBody : Int)
    (notOversized : ¬ Int.ofNat contentLength > maxBody)
    (noOverflow : ¬ swiftIntMaxInt - Int.ofNat bodyStart < Int.ofNat contentLength)
    (available : ¬ bytes.size < bodyStart + contentLength) :
    bodyPlan bytes bodyStart contentLength maxBody =
      consumeFramePlan bodyStart contentLength (bodyStart + contentLength) := by
  unfold bodyPlan
  rw [ite_eq_right notOversized, ite_eq_right noOverflow, ite_eq_right available]

theorem needBodyPlanRequiresMissingBytes (bytes : ByteInput) (bodyStart contentLength total : Nat)
    (maxBody : Int)
    (planned : bodyPlan bytes bodyStart contentLength maxBody =
      needBodyPlan total bodyStart contentLength) :
    total = bodyStart + contentLength ∧ bytes.size < total := by
  unfold bodyPlan at planned
  by_cases oversized : Int.ofNat contentLength > maxBody
  · rw [ite_eq_left oversized] at planned
    injection planned with actionEq _ _ _
    contradiction
  · rw [ite_eq_right oversized] at planned
    by_cases overflow : swiftIntMaxInt - Int.ofNat bodyStart < Int.ofNat contentLength
    · rw [ite_eq_left overflow] at planned
      injection planned with actionEq _ _ _
      contradiction
    · rw [ite_eq_right overflow] at planned
      by_cases missing : bytes.size < bodyStart + contentLength
      · rw [ite_eq_left missing] at planned
        injection planned with _ totalEq _ _
        constructor
        · exact totalEq.symm
        · omega
      · rw [ite_eq_right missing] at planned
        injection planned with actionEq _ _ _
        contradiction

theorem consumePlanIsWithinInput (bytes : ByteInput) (bodyStart contentLength total : Nat)
    (maxBody : Int)
    (planned : bodyPlan bytes bodyStart contentLength maxBody =
      consumeFramePlan bodyStart contentLength total) :
    total = bodyStart + contentLength ∧ total ≤ bytes.size := by
  unfold bodyPlan at planned
  by_cases oversized : Int.ofNat contentLength > maxBody
  · rw [ite_eq_left oversized] at planned
    injection planned with actionEq _ _ _
    contradiction
  · rw [ite_eq_right oversized] at planned
    by_cases overflow : swiftIntMaxInt - Int.ofNat bodyStart < Int.ofNat contentLength
    · rw [ite_eq_left overflow] at planned
      injection planned with actionEq _ _ _
      contradiction
    · rw [ite_eq_right overflow] at planned
      by_cases missing : bytes.size < bodyStart + contentLength
      · rw [ite_eq_left missing] at planned
        injection planned with actionEq _ _ _
        contradiction
      · rw [ite_eq_right missing] at planned
        injection planned with _ firstEq secondEq totalEq
        constructor
        · exact totalEq.symm
        · omega

end ParserProofs.JSONRPCFrame

/-!
# LSP edit range selection (KUU-4944)

Models `declarationModifierInsertionRange` and `constModifierRemovalRange`
in `LSPServer/Features/CodeActionFeature.swift`.

- **override insertion**: the first token that belongs to the diagnostic's
  file, lies inside the diagnostic range, and is `fun`/`val`/`var` — the
  insertion point is its start.
- **const removal**: the first `const` token in the file inside the
  diagnostic range, but only when the *next* token (in file order, no range
  requirement) is a `var` in the same file. When the gap between them is
  horizontal whitespace only, the removal extends to the `var`'s start;
  otherwise it ends at the `const`'s end.

File membership, diagnostic containment, and gap whitespace-ness are
host-computed per token (the gap oracle at index `i` describes the text
between token `i`'s end and token `i+1`'s start).

Token classes: 0 other, 1 fun, 2 val, 3 var, 4 const.
-/

namespace ParserProofs

structure LSPEditToken where
  cls : Nat
  fileMatch : Nat
  inRange : Nat
  gapWS : Nat
  startPos : Nat
  endPos : Nat
  deriving Repr

/-- First in-file, in-range fun/val/var start position, if any. -/
def overrideInsertion : List LSPEditToken → Option Nat
  | [] => none
  | t :: rest =>
    if t.fileMatch == 1 && t.inRange == 1 && (t.cls == 1 || t.cls == 2 || t.cls == 3) then
      some t.startPos
    else overrideInsertion rest

/-- First in-file, in-range `const` whose next token is an in-file `var`. -/
def constRemoval : List LSPEditToken → Option (Nat × Nat)
  | [] => none
  | [_] => none
  | t :: nxt :: rest =>
    if t.fileMatch == 1 && t.inRange == 1 && t.cls == 4 then
      if nxt.cls == 3 && nxt.fileMatch == 1 then
        let endPos := if t.gapWS == 1 then nxt.startPos else t.endPos
        some (t.startPos, endPos)
      else none
    else constRemoval (nxt :: rest)

end ParserProofs

end

section

/-! Language server request filtering and document symbol planning. -/

section
namespace ParserProofs.LSPCodeActionFilter

structure Position where
  line : UInt64
  character : UInt64
  deriving BEq

structure Range where
  start : Position
  stop : Position
  deriving BEq

structure DiagnosticKey where
  range : Range
  code : UInt64
  deriving BEq

structure KindSelector where
  exact : List UInt64
  descendantPrefix : List UInt64

private def before (lhs rhs : Position) : Bool :=
  lhs.line < rhs.line || (lhs.line == rhs.line && lhs.character < rhs.character)

def requestRangeIsValid (request : Range) (documentEnd : Position) : Bool :=
  let zero : UInt64 := 0x8000000000000000
  request.start.line >= zero && request.start.character >= zero &&
    request.stop.line >= zero && request.stop.character >= zero &&
    !before request.stop request.start && !before documentEnd request.stop

def overlaps (lhs rhs : Range) : Bool :=
  !before lhs.stop rhs.start && !before rhs.stop lhs.start

def diagnosticMatches (request : Range) (context : List DiagnosticKey) (candidate : DiagnosticKey) : Bool :=
  overlaps candidate.range request && (context.isEmpty || context.contains candidate)

def kindMatches (only : List KindSelector) (kind : List UInt64) : Bool :=
  only.isEmpty || only.any (fun selector =>
    kind == selector.exact || selector.descendantPrefix.isPrefixOf kind)

def matchingIndices (keep : α → Bool) (candidates : List α) : List Nat :=
  (candidates.zipIdx.filter (fun (candidate, _) => keep candidate)).map Prod.snd

theorem matchingIndices_preserves_order (keep : α → Bool) (candidates : List α) :
    (matchingIndices keep candidates).Sublist (candidates.zipIdx.map Prod.snd) :=
  List.filter_sublist.map _

theorem overlaps_symm (lhs rhs : Range) : overlaps lhs rhs = overlaps rhs lhs := by
  simp only [overlaps, Bool.and_comm]

theorem overlaps_at_shared_endpoint (lhs rhs : Range)
    (touching : lhs.stop = rhs.start) (ordered : before rhs.stop lhs.start = false) :
    overlaps lhs rhs = true := by
  have shared : before rhs.start rhs.start = false := by simp [before]
  simp [overlaps, touching, ordered, shared]

end ParserProofs.LSPCodeActionFilter
end

section
namespace ParserProofs.DocumentSymbolPlan

inductive Shape where
  | classDecl | enumClass | interfaceDecl | objectDecl | functionDecl
  | immutableProperty | mutableProperty | typeAlias | enumEntry
  deriving DecidableEq

inductive Role where
  | topLevel | enumEntry | memberProperty | memberFunction | nestedClass | nestedObject | companion
  deriving DecidableEq

def Role.isMember : Role → Bool
  | .memberProperty | .memberFunction => true
  | _ => false

def Role.tieRank : Role → Nat
  | .topLevel | .enumEntry => 0
  | .memberProperty => 1
  | .memberFunction => 2
  | .nestedClass => 3
  | .nestedObject => 4
  | .companion => 5

-- The result is the LSP SymbolKind wire value.
def symbolKind (shape : Shape) (role : Role) : UInt64 :=
  match shape with
  | .classDecl | .typeAlias => 5
  | .enumClass => 10
  | .interfaceDecl => 11
  | .objectDecl => 19
  | .functionDecl => if role.isMember then 6 else 12
  | .immutableProperty => if role.isMember then 7 else 14
  | .mutableProperty => if role.isMember then 7 else 13
  | .enumEntry => 22

structure Candidate where
  index : UInt64
  line : UInt64
  character : UInt64
  shape : Shape
  role : Role

def Candidate.precedes (lhs rhs : Candidate) : Bool :=
  if lhs.line != rhs.line then lhs.line < rhs.line
  else if lhs.character != rhs.character then lhs.character < rhs.character
  else lhs.role.tieRank ≤ rhs.role.tieRank

def order (children : Bool) (candidates : List Candidate) : List Candidate :=
  if children then
    candidates.mergeSort Candidate.precedes
  else
    candidates

theorem topLevelOrder (candidates : List Candidate) : order false candidates = candidates := rfl

theorem childOrderPermutes (candidates : List Candidate) : (order true candidates).Perm candidates :=
  List.mergeSort_perm _ _

theorem memberPropertiesShareKind (role : Role) (member : role.isMember = true) :
    symbolKind .immutableProperty role = symbolKind .mutableProperty role := by
  simp [symbolKind, member]

end ParserProofs.DocumentSymbolPlan
end

end
