import ParserProofs.IncrementalCache

set_option warningAsError true


namespace ParserProofs.AllOpenSelection

structure Entity where
  kind : Nat
  parentPlusOne : Nat
  isPrivate : Bool
  flags : Nat
  annotations : List String
  deriving Repr

def kindClass := 0
def kindFunction := 1
def kindProperty := 2
def flagFinal := 1
def flagSynthetic := 2
def flagImported := 4
def flagPrecomputed := 8

def hasFlag (flags flag : Nat) : Bool := (flags / flag) % 2 == 1

def hasTrigger (triggers : List String) (entity : Entity) : Bool :=
  entity.annotations.any fun annotation => triggers.contains annotation

def eligibleClass (triggers : List String) (entity : Entity) : Bool :=
  entity.kind == kindClass &&
  !hasFlag entity.flags flagSynthetic &&
  !hasFlag entity.flags flagImported &&
  !hasFlag entity.flags flagPrecomputed &&
  hasTrigger triggers entity

def classIndexes (triggers : List String) (entities : List Entity) : List Nat :=
  (List.range entities.length).filter fun index =>
    match entities[index]? with
    | some entity => eligibleClass triggers entity
    | none => false

def openableMemberKind (kind : Nat) : Bool :=
  kind == kindClass || kind == kindFunction || kind == kindProperty

def directMemberOf (classes : List Nat) (entity : Entity) : Bool :=
  entity.parentPlusOne != 0 && classes.contains (entity.parentPlusOne - 1)

def eligibleMember (classes : List Nat) (entity : Entity) : Bool :=
  directMemberOf classes entity &&
  openableMemberKind entity.kind &&
  !entity.isPrivate &&
  !hasFlag entity.flags flagFinal &&
  !hasFlag entity.flags flagSynthetic &&
  !hasFlag entity.flags flagImported

def memberIndexes (classes : List Nat) (entities : List Entity) : List Nat :=
  (List.range entities.length).filter fun index =>
    match entities[index]? with
    | some entity => eligibleMember classes entity
    | none => false

def selectOpen (triggers : List String) (entities : List Entity) : List Nat :=
  let classes := classIndexes triggers entities
  classes ++ memberIndexes classes entities

def entity (kind parentPlusOne : Nat) (isPrivate : Bool) (flags : Nat) (annotations : List String) : Entity :=
  ⟨kind, parentPlusOne, isPrivate, flags, annotations⟩

theorem annotated_class_and_direct_members_selected_instance :
    selectOpen ["com.example.Entity"] [
      entity kindClass 0 false 0 ["com.example.Entity"],
      entity kindFunction 1 false 0 [],
      entity kindProperty 1 false 0 [],
      entity kindClass 1 false 0 []
    ] = [0, 1, 2, 3] := by native_decide

theorem unannotated_private_final_imported_and_synthetic_excluded_instance :
    selectOpen ["com.example.Entity"] [
      entity kindClass 0 false 0 ["com.example.Entity"],
      entity kindClass 0 false 0 [],
      entity kindFunction 2 false 0 [],
      entity kindFunction 1 true 0 [],
      entity kindFunction 1 false flagFinal [],
      entity kindFunction 1 false flagSynthetic [],
      entity kindFunction 1 false flagImported []
    ] = [0] := by native_decide

theorem precomputed_class_excluded_and_member_precomputed_preserved_instance :
    selectOpen ["com.example.Entity"] [
      entity kindClass 0 false flagPrecomputed ["com.example.Entity"],
      entity kindClass 0 false 0 ["com.example.Entity"],
      entity kindFunction 2 false flagPrecomputed []
    ] = [1, 2] := by native_decide

theorem nested_member_order_instance :
    selectOpen ["com.example.Entity"] [
      entity kindClass 0 false 0 ["com.example.Entity"],
      entity kindClass 1 false 0 [],
      entity kindFunction 2 false 0 []
    ] = [0, 1] := by native_decide

end ParserProofs.AllOpenSelection


namespace ParserProofs.NoArgOverlap

structure ConstructorInput where
  parameterCount : Nat
  defaultFlags : List Bool
  isPrimary : Bool
  deriving Repr

def boolAt (flags : List Bool) (index : Nat) : Bool :=
  match flags[index]? with
  | some true => true
  | _ => false

def allParametersDefaulted (parameterCount : Nat) (flags : List Bool) : Bool :=
  (List.range parameterCount).all fun index => boolAt flags index

def shouldSkip (ctors : List ConstructorInput) : Bool :=
  ctors.any (fun ctor => ctor.parameterCount == 0) ||
  ctors.any (fun ctor => ctor.isPrimary && allParametersDefaulted ctor.parameterCount ctor.defaultFlags)

theorem zero_arg_and_all_default_primary_skip_instance :
    shouldSkip [⟨0, [], false⟩] ∧
    shouldSkip [⟨2, [true, true], true⟩] := by native_decide

theorem secondary_or_missing_defaults_do_not_skip_instance :
    !shouldSkip [⟨2, [true, true], false⟩] ∧
    !shouldSkip [⟨3, [true, true], true⟩] ∧
    !shouldSkip [⟨1, [], true⟩] := by native_decide

theorem mixed_constructors_use_any_match_instance :
    shouldSkip [⟨2, [true, false], true⟩, ⟨0, [], false⟩] ∧
    !shouldSkip [⟨2, [true, false], true⟩, ⟨1, [false], false⟩] := by native_decide

end ParserProofs.NoArgOverlap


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


namespace ParserProofs.PluginOptions

open ParserProofs.CLIArguments

def pluginPrefix : List UInt8 := [0x70, 0x6c, 0x75, 0x67, 0x69, 0x6e, 0x3a]
def colonByte : UInt8 := 0x3a
def equalsByte : UInt8 := 0x3d

def findByteLoop (bytes : List UInt8) (pos finish : Nat) (needle : UInt8) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if pos < finish then
      if bytes.getD pos 0 == needle then
        some pos
      else
        findByteLoop bytes (pos + 1) finish needle fuel
    else
      none

def findByte (bytes : List UInt8) (start : Nat) (needle : UInt8) : Option Nat :=
  findByteLoop bytes start bytes.length needle (bytes.length + 1)

structure PluginOption where
  pluginID : List UInt8
  key : List UInt8
  value : List UInt8
  deriving Repr, BEq

/-- Parse exactly the legacy shape `plugin:<id>:<key>=<value>`. Only the
    first colon and first equals sign are delimiters; later ones remain part
    of the key or value. Empty keys, values, and IDs retain legacy behavior. -/
def parseFlag (bytes : List UInt8) : Option PluginOption :=
  if bytes.take pluginPrefix.length != pluginPrefix then
    none
  else
    match findByte bytes pluginPrefix.length colonByte with
    | none => none
    | some colon =>
      match findByte bytes (colon + 1) equalsByte with
      | none => none
      | some equals =>
        some {
          pluginID := slice bytes pluginPrefix.length (colon - pluginPrefix.length)
          key := slice bytes (colon + 1) (equals - colon - 1)
          value := slice bytes (equals + 1) (bytes.length - equals - 1)
        }

def collectValid : List (List UInt8) → List PluginOption → List PluginOption
  | [], acc => acc.reverse
  | flag :: rest, acc =>
    match parseFlag flag with
    | some option => collectValid rest (option :: acc)
    | none => collectValid rest acc

def serializeOption (option : PluginOption) : List UInt8 :=
  appendFrame (appendFrame (appendFrame [] option.pluginID) option.key) option.value

def serializeOptions (options : List PluginOption) : List UInt8 := Id.run do
  let mut words := (writeU64 options.length).toArray
  for option in options do
    for byte in serializeOption option do
      words := words.push byte
  return words.toList

def plan (bytes : List UInt8) : List UInt8 :=
  match parseInput bytes with
  | some flags => serializeOptions (collectValid flags [])
  | none => []

def valuesFor (bytes : List UInt8) (pluginID key : List UInt8) : Option (List (List UInt8)) :=
  match parseInput bytes with
  | none => none
  | some flags =>
    some ((collectValid flags []).filterMap fun option =>
      if option.pluginID == pluginID && option.key == key then some option.value else none)

def repeatedFixture : List UInt8 :=
  ParserProofs.CLIArguments.encodeInput [
    asciiBytes "plugin:example:annotation=first",
    asciiBytes "not-a-plugin",
    asciiBytes "plugin:other:annotation=ignored",
    asciiBytes "plugin:example:annotation=second=with=equals:and:colon",
    asciiBytes "plugin:example:annotation="
  ]

theorem repeated_values_preserve_input_order_instance :
    valuesFor repeatedFixture (asciiBytes "example") (asciiBytes "annotation") =
      some [asciiBytes "first", asciiBytes "second=with=equals:and:colon", asciiBytes ""] := by
  native_decide

theorem empty_key_and_id_are_preserved_instance :
    valuesFor (ParserProofs.CLIArguments.encodeInput [asciiBytes "plugin::=empty=key"])
      (asciiBytes "") (asciiBytes "") = some [asciiBytes "empty=key"] := by
  native_decide

theorem incomplete_flags_do_not_contribute_instance :
    valuesFor (ParserProofs.CLIArguments.encodeInput [
      asciiBytes "plugin:example-no-option-separator",
      asciiBytes "plugin:example:key-without-equals",
      asciiBytes "plugin:example:key=value"
    ]) (asciiBytes "example") (asciiBytes "key") = some [asciiBytes "value"] := by
  native_decide

theorem malformed_input_is_rejected_instance :
    plan [1, 2, 3] = [] := by native_decide

end ParserProofs.PluginOptions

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

/-
KUU-5010: serialization plugin property selection and SerialName shaping.

Input model: each child declaration of the class carries
- eligibility bits (property kind, non-synthetic, non-static, non-Transient)
- its fallback property name (interned id)
- the first arguments of its `@SerialName` annotations, in order, as byte
  lists (host guarantees ASCII; non-ASCII input is rejected upstream and the
  host falls back).

The scan selects eligible children preserving declaration order, picks the
first shaping-successful annotation argument, and applies the shaping rule:
trim ASCII whitespace, remove every `value=` occurrence, trim again, then
unquote when wrapped in `"`, else use the trimmed text when non-empty.
Shaping failure (empty result) falls back to the property name.
-/

namespace ParserProofs

structure SPChild where
  eligible : Bool
  nameId : Nat
  snArgs : List (List Nat)
  deriving Repr, DecidableEq

def spIsWS (b : Nat) : Bool := b == 32 || b == 9 || b == 10 || b == 13

def spTrim (bytes : List Nat) : List Nat :=
  let rec dropWhileWS : List Nat → List Nat
    | [] => []
    | x :: xs => if spIsWS x then dropWhileWS xs else x :: xs
  dropWhileWS (dropWhileWS bytes.reverse).reverse

/-- Remove every occurrence of `value=` (the bytes of "value=").
    Fuel-bounded; the recursion consumes at least one byte per step, so
    `bytes.length + 1` always suffices. -/
def spStripValueEqF (fuel : Nat) (bytes : List Nat) : List Nat :=
  let needle := [118, 97, 108, 117, 101, 61] -- "value="
  match fuel with
  | 0 => []
  | n + 1 =>
    match bytes with
    | [] => []
    | x :: rest =>
      if needle.isPrefixOf bytes then spStripValueEqF n (bytes.drop 6)
      else x :: spStripValueEqF n rest

def spStripValueEq (bytes : List Nat) : List Nat := spStripValueEqF (bytes.length + 1) bytes

def spShape (bytes : List Nat) : Option (List Nat) :=
  let trimmed := spTrim (spStripValueEq (spTrim bytes))
  if trimmed.length >= 2 && trimmed.head? == some 34 && trimmed.getLast? == some 34 then
    some ((trimmed.drop 1).dropLast)
  else if trimmed.isEmpty then none
  else some trimmed

/-- Only the first annotation argument participates; an empty shaped
    result keeps the property name, matching the host fallback. -/
def spSelectName (nameId : Nat) (args : List (List Nat)) : List Nat ⊕ Nat :=
  match args.head? with
  | none => .inr nameId
  | some a =>
    match spShape a with
    | some shaped => .inl shaped
    | none => .inr nameId

structure SPSelection where
  nameId : Nat
  serialBytes : Option (List Nat)
  deriving Repr, DecidableEq

def spScan (children : List SPChild) : List SPSelection :=
  children.filterMap (fun c =>
    if !c.eligible then none
    else match spSelectName c.nameId c.snArgs with
      | .inl bytes => some ⟨c.nameId, some bytes⟩
      | .inr id => some ⟨id, none⟩)

end ParserProofs
