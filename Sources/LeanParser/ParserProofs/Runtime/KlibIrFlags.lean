/-
Record-shaped KLIB IR flags decision for the generated word binding.
-/
import ParserProofs.KlibIrFlags

namespace ParserProofs.Runtime.KlibIrFlags

open ParserProofs.KlibIrFlags

structure Input where
  raw : UInt64

structure Result where
  visibility : UInt64
  modality : UInt64
  classKind : UInt64
  memberKind : UInt64
  typeParameterVariance : UInt64
  isData : Bool
  isExpectClass : Bool
  isValueClass : Bool
  isFunInterface : Bool
  isOperator : Bool
  isInfix : Bool
  isInline : Bool
  isTailrec : Bool
  isExternalFunction : Bool
  isSuspend : Bool
  isExpectFunction : Bool
  hasNonStableParameterNames : Bool
  isPrimaryConstructor : Bool
  isVar : Bool
  isConst : Bool
  isExpectProperty : Bool
  isInlineAccessor : Bool
  isReified : Bool
  isActual : Bool
  isFinalField : Bool
  isStaticField : Bool
  isFakeOverrideField : Bool
  isLocalVar : Bool

def visibilityOrdinal : Visibility → UInt64
  | .internal => 0
  | .«private» => 1
  | .«protected» => 2
  | .«public» => 3
  | .privateToThis => 4
  | .local => 5

def modalityOrdinal : Modality → UInt64
  | .final => 0
  | .open => 1
  | .abstract => 2
  | .sealed => 3

def classKindOrdinal : ClassKind → UInt64
  | .«class» => 0
  | .interface => 1
  | .enumClass => 2
  | .enumEntry => 3
  | .annotationClass => 4
  | .object => 5
  | .companionObject => 6

def memberKindOrdinal : MemberKind → UInt64
  | .declaration => 0
  | .fakeOverride => 1
  | .delegation => 2
  | .synthesized => 3

def varianceOrdinal : Variance → UInt64
  | .«in» => 0
  | .out => 1
  | .invariant => 2

-- @describe word
def run (input : Input) : Result :=
  let decoded := ParserProofs.KlibIrFlags.decode input.raw
  { visibility := visibilityOrdinal decoded.visibility
    modality := modalityOrdinal decoded.modality
    classKind := classKindOrdinal decoded.classKind
    memberKind := memberKindOrdinal decoded.memberKind
    typeParameterVariance := varianceOrdinal decoded.typeParameterVariance
    isData := decoded.isData
    isExpectClass := decoded.isExpectClass
    isValueClass := decoded.isValueClass
    isFunInterface := decoded.isFunInterface
    isOperator := decoded.isOperator
    isInfix := decoded.isInfix
    isInline := decoded.isInline
    isTailrec := decoded.isTailrec
    isExternalFunction := decoded.isExternalFunction
    isSuspend := decoded.isSuspend
    isExpectFunction := decoded.isExpectFunction
    hasNonStableParameterNames := decoded.hasNonStableParameterNames
    isPrimaryConstructor := decoded.isPrimaryConstructor
    isVar := decoded.isVar
    isConst := decoded.isConst
    isExpectProperty := decoded.isExpectProperty
    isInlineAccessor := decoded.isInlineAccessor
    isReified := decoded.isReified
    isActual := decoded.isActual
    isFinalField := decoded.isFinalField
    isStaticField := decoded.isStaticField
    isFakeOverrideField := decoded.isFakeOverrideField
    isLocalVar := decoded.isLocalVar }

end ParserProofs.Runtime.KlibIrFlags
