set_option warningAsError true

namespace ParserProofs.PowerAssertCaptures

/-- The operator distinction that affects capture ordering. Every ordinary
    operator shares the same left/operator/right capture shape. -/
inductive BinaryCaptureOperator where
  | ordinary
  | logicalAnd
  | logicalOr
  deriving Repr, DecidableEq

/-- Source metadata needed by the capture algorithm. `hasRange` models the
    production arena lookup: a missing range suppresses that subtree and makes
    parent operator-column lookup fall back to the parent start column. -/
structure CaptureCore where
  exprID : Nat
  start : Nat
  finish : Nat
  hasRange : Bool
  deriving Repr, DecidableEq

/-- The expression cases inspected by power-assert capture collection. All
    other expressions are leaves because the production collector does not
    traverse them. -/
inductive CaptureExpr where
  | other (core : CaptureCore)
  | binary (core : CaptureCore) (op : BinaryCaptureOperator) (lhs rhs : CaptureExpr)
  | unary (core : CaptureCore) (operand : CaptureExpr)
  | nameRef (core : CaptureCore)
  | call (core : CaptureCore)
  | memberCall (core : CaptureCore) (receiver : CaptureExpr)
  deriving Repr

structure CaptureText where
  bytes : Array UInt8
  characterWidths : Array Nat
  deriving Repr

structure Capture where
  exprID : Nat
  columnOffset : Nat
  deriving Repr, DecidableEq

def CaptureExpr.core : CaptureExpr → CaptureCore
  | .other core => core
  | .binary core _ _ _ => core
  | .unary core _ => core
  | .nameRef core => core
  | .call core => core
  | .memberCall core _ => core

def CaptureExpr.rangeFinish? : CaptureExpr → Option Nat
  | expr => if expr.core.hasRange then some expr.core.finish else none

def CaptureExpr.rangeStart? : CaptureExpr → Option Nat
  | expr => if expr.core.hasRange then some expr.core.start else none

def characterCount (text : CaptureText) : Nat := text.characterWidths.size

def validStartColumn (text : CaptureText) (baseOffset start : Nat) : Bool :=
  start ≥ baseOffset && start - baseOffset < characterCount text

def characterByteOffset (text : CaptureText) (characterIndex : Nat) : Nat :=
  (text.characterWidths.toList.take characterIndex).foldl (· + ·) 0

def byteAt (text : CaptureText) (byteIndex : Nat) : UInt8 :=
  text.bytes.getD byteIndex 0

def isDotCharacter (text : CaptureText) (characterIndex : Nat) : Bool :=
  text.characterWidths.getD characterIndex 0 == 1 &&
    byteAt text (characterByteOffset text characterIndex) == 46

def firstDotCharacterFrom (text : CaptureText) (dropCount : Nat) : Option Nat :=
  (List.range (characterCount text)).find? fun index =>
    index ≥ dropCount && isDotCharacter text index

/-- Member captures use the character after the first dot following the
    receiver. The production scanner counts Swift characters, while source
    ranges are byte offsets; `characterWidths` is therefore part of the typed
    input instead of an approximation inside Lean. -/
def memberCaptureColumn (text : CaptureText) (baseOffset start : Nat)
    (receiverFinish : Option Nat) : Nat :=
  match receiverFinish with
  | none => start - baseOffset
  | some finish =>
    match firstDotCharacterFrom text (finish - baseOffset) with
    | some dotIndex => dotIndex + 1
    | none => start - baseOffset

def scanByteRangeAux (text : CaptureText) (position stop fuel : Nat) : Option Nat :=
  match fuel with
  | 0 => none
  | fuel + 1 =>
    if position ≥ stop then
      none
    else
      let byte := byteAt text position
      if position < text.bytes.size && byte != 32 && byte != 9 then
        some position
      else
        scanByteRangeAux text (position + 1) stop fuel

/-- Scan the byte interval between two operands for the first non-space,
    non-tab byte. The interval upper bound is checked against the production
    call-line character count, deliberately preserving that historical mixed
    byte/character contract. -/
def scanOperatorBytes (text : CaptureText) (start finish : Nat) : Option Nat :=
  scanByteRangeAux text start finish (finish - start)

def binaryOperatorColumn (text : CaptureText) (baseOffset : Nat)
    (lhsFinish rhsStart : Option Nat) : Option Nat := do
  let lhsFinish ← lhsFinish
  let rhsStart ← rhsStart
  if lhsFinish ≥ baseOffset && rhsStart ≥ baseOffset then
    let start := lhsFinish - baseOffset
    let finish := rhsStart - baseOffset
    if finish ≤ characterCount text && start < finish then
      some ((scanOperatorBytes text start finish).getD start)
    else
      none
  else
    none

/-- Collect captures in the same order as the production implementation:
    ordinary binary expressions are left/operator/right, short-circuit binary
    expressions are only the operator result, unary expressions are operator
    then operand, and member calls are receiver then member access. -/
def collect (text : CaptureText) (baseOffset : Nat) (expr : CaptureExpr) : List Capture :=
  if !expr.core.hasRange then
    []
  else if !validStartColumn text baseOffset expr.core.start then
    []
  else
    match expr with
    | .other _ => []
    | .binary core op lhs rhs =>
      let startColumn := core.start - baseOffset
      let operatorColumn := (binaryOperatorColumn text baseOffset lhs.rangeFinish? rhs.rangeStart?).getD startColumn
      if op == .logicalAnd || op == .logicalOr then
        [{ exprID := core.exprID, columnOffset := operatorColumn }]
      else
        collect text baseOffset lhs ++
          [{ exprID := core.exprID, columnOffset := operatorColumn }] ++
          collect text baseOffset rhs
    | .unary core operand =>
      { exprID := core.exprID, columnOffset := core.start - baseOffset } ::
        collect text baseOffset operand
    | .nameRef core =>
      [{ exprID := core.exprID, columnOffset := core.start - baseOffset }]
    | .call core =>
      [{ exprID := core.exprID, columnOffset := core.start - baseOffset }]
    | .memberCall core receiver =>
      let column := memberCaptureColumn text baseOffset core.start receiver.rangeFinish?
      let memberCaptures :=
        if column < characterCount text then
          [{ exprID := core.exprID, columnOffset := column }]
        else
          []
      collect text baseOffset receiver ++ memberCaptures

theorem short_circuit_and_captures_only_overall_result
    (text : CaptureText) (baseOffset : Nat) (core : CaptureCore) (lhs rhs : CaptureExpr)
    (valid : validStartColumn text baseOffset core.start = true)
    (hasRange : core.hasRange = true) :
    collect text baseOffset (.binary core .logicalAnd lhs rhs) =
      [{
        exprID := core.exprID,
        columnOffset := (binaryOperatorColumn text baseOffset lhs.rangeFinish? rhs.rangeStart?).getD (core.start - baseOffset)
      }] := by
  simp [collect, valid, hasRange, CaptureExpr.core]

theorem short_circuit_or_captures_only_overall_result
    (text : CaptureText) (baseOffset : Nat) (core : CaptureCore) (lhs rhs : CaptureExpr)
    (valid : validStartColumn text baseOffset core.start = true)
    (hasRange : core.hasRange = true) :
    collect text baseOffset (.binary core .logicalOr lhs rhs) =
      [{
        exprID := core.exprID,
        columnOffset := (binaryOperatorColumn text baseOffset lhs.rangeFinish? rhs.rangeStart?).getD (core.start - baseOffset)
      }] := by
  simp [collect, valid, hasRange, CaptureExpr.core]

theorem ordinary_binary_capture_order
    (text : CaptureText) (baseOffset : Nat) (core : CaptureCore) (lhs rhs : CaptureExpr)
    (valid : validStartColumn text baseOffset core.start = true)
    (hasRange : core.hasRange = true) :
    collect text baseOffset (.binary core .ordinary lhs rhs) =
      collect text baseOffset lhs ++
        [{
          exprID := core.exprID,
          columnOffset := (binaryOperatorColumn text baseOffset lhs.rangeFinish? rhs.rangeStart?).getD (core.start - baseOffset)
        }] ++
        collect text baseOffset rhs := by
  simp [collect, valid, hasRange, CaptureExpr.core]

theorem unary_capture_order
    (text : CaptureText) (baseOffset : Nat) (core : CaptureCore) (operand : CaptureExpr)
    (valid : validStartColumn text baseOffset core.start = true)
    (hasRange : core.hasRange = true) :
    collect text baseOffset (.unary core operand) =
      { exprID := core.exprID, columnOffset := core.start - baseOffset } ::
        collect text baseOffset operand := by
  simp [collect, valid, hasRange, CaptureExpr.core]

theorem member_capture_order
    (text : CaptureText) (baseOffset : Nat) (core : CaptureCore) (receiver : CaptureExpr)
    (valid : validStartColumn text baseOffset core.start = true)
    (hasRange : core.hasRange = true) :
    collect text baseOffset (.memberCall core receiver) =
      collect text baseOffset receiver ++
        (if memberCaptureColumn text baseOffset core.start receiver.rangeFinish? < characterCount text then
          [{
            exprID := core.exprID,
            columnOffset := memberCaptureColumn text baseOffset core.start receiver.rangeFinish?
          }]
        else
          []) := by
  simp [collect, valid, hasRange, CaptureExpr.core]

theorem invalid_start_suppresses_whole_subtree
    (text : CaptureText) (baseOffset : Nat) (expr : CaptureExpr)
    (invalid : validStartColumn text baseOffset expr.core.start = false) :
    collect text baseOffset expr = [] := by
  cases expr <;> simp [CaptureExpr.core] at invalid <;> simp [collect, invalid, CaptureExpr.core]

theorem missing_range_suppresses_whole_subtree
    (text : CaptureText) (baseOffset : Nat) (expr : CaptureExpr)
    (missing : expr.core.hasRange = false) :
    collect text baseOffset expr = [] := by
  cases expr <;> simp [CaptureExpr.core] at missing <;> simp [collect, missing, CaptureExpr.core]

/-- Fixed-width node records in the typed word input. Child fields store the
    child node index plus one so zero can mean absence. -/
def wireNodeWidth := 8

def wireKindOther := 0
def wireKindBinary := 1
def wireKindUnary := 2
def wireKindNameRef := 3
def wireKindCall := 4
def wireKindMemberCall := 5

def wireOperatorOrdinary := 0
def wireOperatorLogicalAnd := 1
def wireOperatorLogicalOr := 2

structure WireNode where
  kind : Nat
  exprID : Nat
  start : Nat
  finish : Nat
  firstChildPlusOne : Nat
  secondChildPlusOne : Nat
  operatorTag : Nat
  hasRange : Nat
  deriving Repr, DecidableEq

def wordAt (words : Array Nat) (index : Nat) : Nat :=
  words.getD index 0

def wireNodeAt (words : Array Nat) (index : Nat) : WireNode :=
  let offset := 1 + index * wireNodeWidth
  {
    kind := wordAt words offset
    exprID := wordAt words (offset + 1)
    start := wordAt words (offset + 2)
    finish := wordAt words (offset + 3)
    firstChildPlusOne := wordAt words (offset + 4)
    secondChildPlusOne := wordAt words (offset + 5)
    operatorTag := wordAt words (offset + 6)
    hasRange := wordAt words (offset + 7)
  }

def wireCore (node : WireNode) : CaptureCore :=
  ⟨node.exprID, node.start, node.finish, node.hasRange != 0⟩

def decodeWireOperator : Nat → Option BinaryCaptureOperator
  | 0 => some .ordinary
  | 1 => some .logicalAnd
  | 2 => some .logicalOr
  | _ => none

def decodeChildIndex (childPlusOne nodeCount : Nat) : Option Nat :=
  if childPlusOne == 0 then
    none
  else
    let index := childPlusOne - 1
    if index < nodeCount then some index else none

def decodeWireExpr (words : Array Nat) (nodeCount : Nat) : Nat → Nat → Option CaptureExpr
  | 0, _ => none
  | fuel + 1, index =>
    if index ≥ nodeCount then
      none
    else
      let node := wireNodeAt words index
      let core := wireCore node
      match node.kind with
      | 0 => some (.other core)
      | 1 => do
        let op ← decodeWireOperator node.operatorTag
        let lhsIndex ← decodeChildIndex node.firstChildPlusOne nodeCount
        let rhsIndex ← decodeChildIndex node.secondChildPlusOne nodeCount
        let lhs ← decodeWireExpr words nodeCount fuel lhsIndex
        let rhs ← decodeWireExpr words nodeCount fuel rhsIndex
        some (.binary core op lhs rhs)
      | 2 => do
        let operandIndex ← decodeChildIndex node.firstChildPlusOne nodeCount
        let operand ← decodeWireExpr words nodeCount fuel operandIndex
        some (.unary core operand)
      | 3 => some (.nameRef core)
      | 4 => some (.call core)
      | 5 => do
        let receiverIndex ← decodeChildIndex node.firstChildPlusOne nodeCount
        let receiver ← decodeWireExpr words nodeCount fuel receiverIndex
        some (.memberCall core receiver)
      | _ => none

def sliceWords (words : Array Nat) (start count : Nat) : Array Nat :=
  (List.range count).foldl (fun values index => values.push (wordAt words (start + index))) #[]

def natSum (values : Array Nat) : Nat :=
  values.toList.foldl (· + ·) 0

def parseWireText (words : Array Nat) (position : Nat) : Option CaptureText := do
  if position + 2 > words.size then
    none
  else
    let characterTotal := wordAt words position
    let widthCount := wordAt words (position + 1)
    if characterTotal != widthCount then
      none
    else
      let widthsStart := position + 2
      let byteCountPosition := widthsStart + widthCount
      if byteCountPosition ≥ words.size then
        none
      else
        let byteCount := wordAt words byteCountPosition
        let bytesStart := byteCountPosition + 1
        if bytesStart + byteCount != words.size then
          none
        else
          let widths := sliceWords words widthsStart widthCount
          let byteWords := sliceWords words bytesStart byteCount
          if natSum widths != byteCount || byteWords.toList.any (· > 255) then
            none
          else
            some {
              bytes := byteWords.map UInt8.ofNat
              characterWidths := widths
            }

def decodeWireInput (words : Array Nat) (rootIndex : Nat) : Option (CaptureText × CaptureExpr) := do
  if words.size == 0 then
    none
  else
    let nodeCount := wordAt words 0
    let nodesEnd := 1 + nodeCount * wireNodeWidth
    if nodeCount == 0 || rootIndex ≥ nodeCount || nodesEnd > words.size then
      none
    else
      let expr ← decodeWireExpr words nodeCount (nodeCount + 1) rootIndex
      let text ← parseWireText words nodesEnd
      some (text, expr)

def collectWire (words : Array Nat) (rootIndex baseOffset : Nat) : Option (List Capture) := do
  let (text, expr) ← decodeWireInput words rootIndex
  some (collect text baseOffset expr)

def encodeCaptures (captures : List Capture) : Array UInt64 :=
  captures.foldl (fun words capture =>
    (words.push (UInt64.ofNat capture.exprID)).push (UInt64.ofNat capture.columnOffset)) #[]

private def asciiText (text : String) : CaptureText :=
  let bytes := text.toUTF8.toList.toArray
  ⟨bytes, bytes.map (fun _ => 1)⟩

private def core (id start finish : Nat) : CaptureCore :=
  ⟨id, start, finish, true⟩

private def name (id start finish : Nat) : CaptureExpr := .nameRef (core id start finish)

example :
    collect (asciiText "require(a + b == c)") 0
      (.binary (core 4 8 18) .ordinary
        (.binary (core 2 8 13) .ordinary (name 1 8 9) (name 3 12 13))
        (name 5 17 18)) =
      [
        ⟨1, 8⟩, ⟨2, 10⟩, ⟨3, 12⟩, ⟨4, 14⟩, ⟨5, 17⟩
      ] := by native_decide

example :
    collect (asciiText "require(left && right())") 0
      (.binary (core 3 8 24) .logicalAnd (name 1 8 12) (.call (core 2 16 23))) =
      [⟨3, 13⟩] := by native_decide

example :
    collect (asciiText "require(!ready)") 0
      (.unary (core 2 8 15) (name 1 9 14)) =
      [⟨2, 8⟩, ⟨1, 9⟩] := by native_decide

example :
    collect (asciiText "require(user.isValid)") 0
      (.memberCall (core 2 8 20) (name 1 8 12)) =
      [⟨1, 8⟩, ⟨2, 13⟩] := by native_decide

end ParserProofs.PowerAssertCaptures
