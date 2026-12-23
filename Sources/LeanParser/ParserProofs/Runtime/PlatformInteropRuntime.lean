import ParserProofs.GeneratedEnumCodes
import ParserProofs.PlatformInterop

namespace ParserProofs.Runtime.CollectionFallbackElementFFI

open ParserProofs.CollectionFallbackElement

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (context : USize) (index value : UInt64) : IO Unit

private def missing : UInt64 := 0xffffffffffffffff

private def optionalType (word : UInt64) : Option UInt64 :=
  if word == missing then none else some word

/-
The header holds Any, the optional range element, and Map.Entry availability.
Node records follow in index order, starting at the receiver:
ignored [0], intersection [1, count, partIndices...], nominal
[2, isMap, argumentCount, firstArgument, secondArgument, primitiveElement],
parameter [3, count, boundIndices...].
Missing TypeIDs are UINT64_MAX. Output is one element TypeID or the two Map.Entry arguments.
-/
private def readNodes (word : Nat → UInt64) (count : Nat) : Option (Array Node) := do
  let mut nodes := #[]
  let mut cursor := 3
  for _ in [:count - 3] do
    if cursor == count then break
    let tag := word cursor
    match tag with
    | 0 =>
      nodes := nodes.push .ignored
      cursor := cursor + 1
    | 1 | 3 =>
      guard (cursor + 2 ≤ count)
      let childCount := (word (cursor + 1)).toNat
      cursor := cursor + 2
      guard (childCount ≤ count - cursor)
      let mut children := #[]
      for index in [cursor:cursor + childCount] do
        children := children.push (word index).toNat
      nodes := nodes.push (if tag == 1 then .intersection children.toList else .parameter children.toList)
      cursor := cursor + childCount
    | 2 =>
      guard (cursor + 6 ≤ count)
      nodes := nodes.push (.nominal {
        isMap := word (cursor + 1) == 1
        argumentCount := (word (cursor + 2)).toNat
        firstArgument := optionalType (word (cursor + 3))
        secondArgument := optionalType (word (cursor + 4))
        primitiveElement := optionalType (word (cursor + 5))
      })
      cursor := cursor + 6
    | _ => none
  return nodes

private def selectInput (word : Nat → UInt64) (count : Nat) : Option Selection := do
  guard (count ≥ 3)
  let nodes ← readNodes word count
  return select nodes (word 0) (optionalType (word 1)) (word 2 == 1)

@[export kswiftk_lean_collection_fallback_element_compute]
def compute (context : USize) (count : UInt64) : IO UInt64 := do
  let some selected := selectInput (fun index => readWord context index.toUInt64) count.toNat
    | return missing
  match selected with
  | .element type =>
    writeWord context 0 type
    return 1
  | .entry key value =>
    writeWord context 0 key
    writeWord context 1 value
    return 2

structure Input where
  words : Array UInt64

structure Result where
  count : UInt8
  first : UInt64
  second : UInt64

-- @describe word ParserProofs.Runtime.CollectionFallbackElementFFI.run
def run (input : Input) : Result :=
  match selectInput (fun index => input.words.getD index missing) input.words.size with
  | none => ⟨0, 0, 0⟩
  | some (.element type) => ⟨1, type, 0⟩
  | some (.entry key value) => ⟨2, key, value⟩

end ParserProofs.Runtime.CollectionFallbackElementFFI

/-
Record-shaped constant integer arithmetic for the generated word binding.
-/

namespace ParserProofs.Runtime.ConstantIntegerArithmetic

structure Input where
  widthCode : UInt8
  opCode : UInt8
  lhs : UInt64
  rhs : UInt64

structure Result where
  valid : UInt8
  value : UInt64

private def decodeWidth : UInt8 → Option ParserProofs.ConstantIntegerArithmetic.Width
  | 32 => some .int32
  | 64 => some .int64
  | _ => none

private def decodeOperation : UInt8 → Option ParserProofs.ConstantIntegerArithmetic.Operation
  | 0 => some .add
  | 1 => some .subtract
  | 2 => some .multiply
  | 3 => some .divide
  | 4 => some .remainder
  | 5 => some .bitwiseAnd
  | 6 => some .bitwiseOr
  | 7 => some .bitwiseXor
  | 8 => some .shl
  | 9 => some .shr
  | 10 => some .ushr
  | 11 => some .signedNarrow
  | 12 => some .unsignedNarrow
  | 13 => some .narrowedShr
  | _ => none

-- @describe word ParserProofs.Runtime.ConstantIntegerArithmetic.run
def run (input : Input) : Result :=
  match decodeWidth input.widthCode, decodeOperation input.opCode with
  | some width, some op =>
    match ParserProofs.ConstantIntegerArithmetic.evaluateWord width op input.lhs.toBitVec input.rhs.toBitVec with
    | some result => ⟨1, UInt64.ofBitVec result⟩
    | none => ⟨0, 0⟩
  | _, _ => ⟨0, 0⟩

end ParserProofs.Runtime.ConstantIntegerArithmetic

namespace ParserProofs.Runtime.FloatingPointRangeContains

open ParserProofs.FloatingPointRangeContains

structure ContainsInput where
  hasElementType : Bool
  elementType : UInt64
  valueType : UInt64
  floatType : UInt64
  doubleType : UInt64
  rangeOperator : UInt8

structure ContainsResult where
  plan : UInt8

-- @describe word ParserProofs.Runtime.FloatingPointRangeContains.run
def run (input : ContainsInput) : ContainsResult :=
  ⟨encodePlan (plan {
    hasElementType := input.hasElementType
    elementType := input.elementType
    valueType := input.valueType
    floatType := input.floatType
    doubleType := input.doubleType
    rangeOperator := input.rangeOperator
  })⟩

end ParserProofs.Runtime.FloatingPointRangeContains

/-
Record-shaped integer narrowing plan for the generated scalar binding.
-/

namespace ParserProofs.Runtime.IntegerNarrowing

open ParserProofs.IntegerNarrowing

structure Input where
  operation : Operation
  resultKind : ResultKind

structure Result where
  shift : Option ShiftCallee
  wrapper : Option Wrapper

-- @describe scalar ParserProofs.Runtime.IntegerNarrowing.run
def run (input : Input) : Result :=
  let plan := selectPlan input.operation input.resultKind
  ⟨plan.shift, plan.wrapper⟩

end ParserProofs.Runtime.IntegerNarrowing

/-
Byte-array @IntroducedAt overload planning for the generated word binding.
-/

namespace ParserProofs.Runtime.IntroducedAtPlans

structure ScanInput where
  bytes : ByteArray
  parameterCount : UInt64
  versionCount : UInt64
  hasJvmOverloads : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.IntroducedAtPlans.run
def run (input : ScanInput) : ScanResult :=
  let parameterCount := input.parameterCount.toNat
  let logicalBytes := (input.bytes.toList).take (parameterCount * 3)
  let params := ParserProofs.IntroducedAtPlans.parseParams logicalBytes parameterCount
  let words : List UInt64 := (ParserProofs.IntroducedAtPlans.encodeOverloadPlans params input.versionCount.toNat (input.hasJvmOverloads != 0)).map UInt64.ofNat
  ⟨words.toArray⟩

end ParserProofs.Runtime.IntroducedAtPlans

/-
Byte-array @IntroducedAt version comparison for the generated word binding.
-/

namespace ParserProofs.Runtime.IntroducedAtVersion

structure ScanInput where
  bytes : ByteArray
  leftLength : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.IntroducedAtVersion.run
def run (input : ScanInput) : ScanResult :=
  let leftLength := input.leftLength.toNat
  let bytes := input.bytes.toList
  let left := bytes.take leftLength
  let right := bytes.drop leftLength
  let ordering := ParserProofs.IntroducedAtVersion.compareVersions left right
  let encoded : UInt64 := if ordering < 0 then 0 else if ordering > 0 then 2 else 1
  ⟨#[encoded]⟩

end ParserProofs.Runtime.IntroducedAtVersion

/-
Record-shaped Iterable element-access planning for the generated word binding.
-/

namespace ParserProofs.Runtime.IterableElementPlan

open ParserProofs.IterableElementPlan

structure ScanInput where
  calleeName : ByteArray
  isSequenceReceiver : Bool
  isCollectionReceiver : Bool
  isIterableReceiver : Bool
  argumentCount : UInt64
  safeCall : Bool

structure ScanResult where
  applies : Bool
  arityAccepted : Bool
  expectedArgumentCount : UInt64
  defaultLambdaShape : UInt8
  nullableElementResult : Bool
  wrapResultForSafeCall : Bool
  sourceBindPolicy : UInt8
  unmarkHOFArgumentsAfterBind : Bool

private def shapeCode : DefaultLambdaShape → UInt8
  | .none => 0
  | .intToElement => 1

private def policyCode : SourceBindPolicy → UInt8
  | .none => 0
  | .listThenIterable => 1

-- @describe word ParserProofs.Runtime.IterableElementPlan.run
def run (input : ScanInput) : ScanResult :=
  let facts : ReceiverFacts := ⟨
    input.isSequenceReceiver,
    input.isCollectionReceiver,
    input.isIterableReceiver,
    input.argumentCount.toNat,
    input.safeCall
  ⟩
  let plan := selectPlan (calleeKind input.calleeName.toList) facts
  ⟨
    plan.applies,
    plan.arityAccepted,
    UInt64.ofNat plan.expectedArgumentCount,
    shapeCode plan.defaultLambdaShape,
    plan.nullableElementResult,
    plan.wrapResultForSafeCall,
    policyCode plan.sourceBindPolicy,
    plan.unmarkHOFArgumentsAfterBind
  ⟩

end ParserProofs.Runtime.IterableElementPlan

namespace ParserProofs.Runtime.JavaPlatformNullReturn

open ParserProofs.JavaPlatformNullReturningSignatures

structure ReturnInput where
  kind : TypeKind
  nullable : Bool
  isClassParameter : Bool

structure ReturnResult where
  adjustment : ReturnAdjustment

-- @describe scalar ParserProofs.Runtime.JavaPlatformNullReturn.run
def run (input : ReturnInput) : ReturnResult :=
  ⟨returnAdjustment input.kind input.nullable input.isClassParameter⟩

end ParserProofs.Runtime.JavaPlatformNullReturn

namespace ParserProofs.Runtime.JavaPlatformNullArgument

open ParserProofs.JavaPlatformNullReturningSignatures

structure ArgumentInput where
  kind : TypeKind

structure ArgumentResult where
  makePlatform : Bool

-- @describe scalar ParserProofs.Runtime.JavaPlatformNullArgument.run
def run (input : ArgumentInput) : ArgumentResult :=
  ⟨adjustArgument input.kind⟩

end ParserProofs.Runtime.JavaPlatformNullArgument

/-
Record-shaped Java properties parse for the generated scan binding.
Input words are UTF-16 code units; the trailing output array reproduces the
legacy encoding: [0, pairCount, (keyLen, key..., valueLen, value...)...] or [1]
for a malformed Unicode escape.
-/

namespace ParserProofs.Runtime.JavaProperties

open ParserProofs.JavaProperties

structure Input where
  units : Array UInt64

structure Result where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.JavaProperties.run
def run (input : Input) : Result :=
  let units := input.units.toList
  if units.any (· > 65535) then
    ⟨#[1]⟩
  else
    match javaPropertiesParse (units.map UInt64.toNat) with
    | .ok properties =>
      ⟨((javaPropertiesEncodePairs properties).map UInt64.ofNat).toArray⟩
    | .error .malformedUnicodeEscape =>
      ⟨#[1]⟩

end ParserProofs.Runtime.JavaProperties

namespace ParserProofs.Runtime.JsExportDeclarationPlan

open ParserProofs.JsExportDeclarationPlan
open ParserProofs.OverrideVisibility (Visibility)

structure Input where
  kind : Kind
  isMember : Bool
  visibility : Visibility
  isTopLevel : Bool
  fileExported : Bool
  explicitlyExported : Bool

structure Result where
  check : Option Check

-- @describe scalar ParserProofs.Runtime.JsExportDeclarationPlan.run
def run (input : Input) : Result :=
  let site := if input.isMember then Site.member input.visibility
              else Site.declaration input.isTopLevel input.fileExported input.explicitlyExported
  ⟨declarationCheck input.kind site⟩

end ParserProofs.Runtime.JsExportDeclarationPlan

namespace ParserProofs.Runtime.JsExportFunctionChecks

open ParserProofs.JsExportDeclarationPlan

structure Input where
  isSuspend : Bool

structure Result where
  first : Option FunctionCheck
  second : Option FunctionCheck
  third : Option FunctionCheck

-- @describe scalar ParserProofs.Runtime.JsExportFunctionChecks.run
def run (input : Input) : Result :=
  let checks := functionChecks input.isSuspend
  ⟨checks[0]?, checks[1]?, checks[2]?⟩

end ParserProofs.Runtime.JsExportFunctionChecks

/-
Record-shaped XML entity decode for the generated scan binding.
Scalars arrive as a word array of UTF-32 code units.
-/

namespace ParserProofs.Runtime.XMLEntity

open ParserProofs.XMLEntity

structure Input where
  scalars : Array UInt64
  start : UInt64

structure Result where
  status : UInt64
  scalar : UInt64
  next : UInt64

private def statusCode : EntityStatus → Nat
  | .success => 0
  | .missingSemicolon => 1
  | .unknownEntity => 2
  | .notEntity => 3

private def scalarInputOf (scalars : Array UInt64) : ScalarInput :=
  ⟨scalars.size, fun index => scalars[index]!.toNat⟩

-- @describe word ParserProofs.Runtime.XMLEntity.run
def run (input : Input) : Result :=
  let plan := decodeEntityAt (scalarInputOf input.scalars) input.start.toNat
  ⟨UInt64.ofNat (statusCode plan.status), UInt64.ofNat plan.scalar, UInt64.ofNat plan.next⟩

end ParserProofs.Runtime.XMLEntity
