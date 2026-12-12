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
private def readNodes (context : USize) (count : Nat) : Option (Array Node) := do
  let word := fun index : Nat => readWord context index.toUInt64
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

@[export kswiftk_lean_collection_fallback_element_compute]
def compute (context : USize) (count : UInt64) : IO UInt64 := do
  if count < 3 then return missing
  let some nodes := readNodes context count.toNat | return missing
  match select nodes (readWord context 0) (optionalType (readWord context 1)) (readWord context 2 == 1) with
  | .element type =>
    writeWord context 0 type
    return 1
  | .entry key value =>
    writeWord context 0 key
    writeWord context 1 value
    return 2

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
  operation : UInt8
  resultKind : UInt8

structure Result where
  plan : UInt16

private def decodeOperation : UInt8 → Operation
  | 1 => .add
  | 2 => .sub
  | 3 => .arithmetic
  | 4 => .inv
  | 5 => .shl
  | 6 => .shr
  | 7 => .ushr
  | _ => .other

private def decodeResultKind : UInt8 → ResultKind
  | 1 => .byte
  | 2 => .short
  | 3 => .int
  | 4 => .long
  | 5 => .ubyte
  | 6 => .ushort
  | 7 => .uint
  | 8 => .ulong
  | 9 => .char
  | _ => .other

private def shiftTag : Option ShiftCallee → UInt16
  | none => 0
  | some .ishl => 1
  | some .ishr => 2
  | some .iushr => 3
  | some .lshl => 4
  | some .lshr => 5
  | some .lushr => 6

private def wrapperTag : Option Wrapper → UInt16
  | none => 0
  | some .intNarrow => 1
  | some .uintNarrow => 2
  | some .intToUByte => 3
  | some .intToUShort => 4
  | some .intToChar => 5

-- @describe scalar ParserProofs.Runtime.IntegerNarrowing.run
def run (input : Input) : Result :=
  let plan := selectPlan (decodeOperation input.operation) (decodeResultKind input.resultKind)
  ⟨shiftTag plan.shift ||| (wrapperTag plan.wrapper <<< 8)⟩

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
  kind : UInt8
  nullable : UInt8
  isClassParameter : UInt8

structure ReturnResult where
  adjustment : UInt8

def decodeKind (tag : UInt8) : TypeKind :=
  match tag.toNat with
  | 1 => .typeParameter
  | 2 => .classType
  | 3 => .stringOrAny
  | _ => .other

-- @describe scalar ParserProofs.Runtime.JavaPlatformNullReturn.run
def run (input : ReturnInput) : ReturnResult :=
  match returnAdjustment (decodeKind input.kind) (input.nullable != 0) (input.isClassParameter != 0) with
  | .keep => ⟨0⟩
  | .makePlatform => ⟨1⟩
  | .makePlatformWithArguments => ⟨2⟩

end ParserProofs.Runtime.JavaPlatformNullReturn

namespace ParserProofs.Runtime.JavaPlatformNullArgument

open ParserProofs.Runtime.JavaPlatformNullReturn

structure ArgumentInput where
  kind : UInt8

structure ArgumentResult where
  makePlatform : UInt8

-- @describe scalar ParserProofs.Runtime.JavaPlatformNullArgument.run
def run (input : ArgumentInput) : ArgumentResult :=
  if ParserProofs.JavaPlatformNullReturningSignatures.adjustArgument
      (JavaPlatformNullReturn.decodeKind input.kind) then
    ⟨1⟩
  else
    ⟨0⟩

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
open ParserProofs.GeneratedEnumCodes

structure Input where
  kind : UInt8
  isMember : UInt8
  visibility : UInt8
  isTopLevel : UInt8
  fileExported : UInt8
  explicitlyExported : UInt8

structure Result where
  check : UInt8

private def decodeKind : UInt8 → Kind
  | 1 => .function
  | 2 => .property
  | 3 => .classLike
  | 4 => .constructor
  | _ => .other

private def decodeVisibility (tag : UInt8) : Visibility :=
  if tag.toNat == swiftVisibilityPublic then .publicMember
  else if tag.toNat == swiftVisibilityInternal then .internalMember
  else if tag.toNat == swiftVisibilityProtected then .protectedMember
  else .privateMember

private def encodeCheck : Option Check → UInt8
  | none => 0
  | some .function => 1
  | some .property => 2
  | some .members => 3
  | some .constructorParameters => 4

-- @describe scalar ParserProofs.Runtime.JsExportDeclarationPlan.run
def run (input : Input) : Result :=
  let site := if input.isMember != 0 then Site.member (decodeVisibility input.visibility)
              else Site.declaration (input.isTopLevel != 0) (input.fileExported != 0)
                (input.explicitlyExported != 0)
  ⟨encodeCheck (declarationCheck (decodeKind input.kind) site)⟩

end ParserProofs.Runtime.JsExportDeclarationPlan

namespace ParserProofs.Runtime.JsExportFunctionChecks

open ParserProofs.JsExportDeclarationPlan

structure Input where
  isSuspend : UInt8

structure Result where
  first : UInt8
  second : UInt8
  third : UInt8

private def encodeCheck : Option FunctionCheck → UInt8
  | none => 0
  | some .suspendDiagnostic => 1
  | some .parameters => 2
  | some .returnType => 3

-- @describe scalar ParserProofs.Runtime.JsExportFunctionChecks.run
def run (input : Input) : Result :=
  let checks := functionChecks (input.isSuspend != 0)
  ⟨encodeCheck checks[0]?, encodeCheck checks[1]?, encodeCheck checks[2]?⟩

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
