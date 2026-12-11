set_option warningAsError true

namespace ParserProofs.TailResultConversion

def kkOpCastPrefix : List UInt8 := "kk_op_cast".toUTF8.toList
def kkUnboxPrefix : List UInt8 := "kk_unbox".toUTF8.toList
def kkBoxPrefix : List UInt8 := "kk_box".toUTF8.toList
def kkIntNarrowPrefix : List UInt8 := "kk_int_narrow".toUTF8.toList
def kkLongNarrowPrefix : List UInt8 := "kk_long_narrow".toUTF8.toList
def suspendedTokenName : List UInt8 := "kk_coroutine_suspended".toUTF8.toList

def conversionPrefixes : List (List UInt8) := [
  kkOpCastPrefix,
  kkUnboxPrefix,
  kkBoxPrefix,
  kkIntNarrowPrefix,
  kkLongNarrowPrefix,
]

/-- UTF-8 callee-name classification used by coroutine tail-position analysis. -/
def isTailResultConversionCallee (input : List UInt8) : Bool :=
  conversionPrefixes.any fun candidate => candidate.isPrefixOf input

inductive CallRoute where
  | reject
  | suspendedToken
  | forwardDerivedResult
  deriving DecidableEq, Repr

def classifyCall (name : List UInt8) (isVirtual hasSymbol isSuspendCall hasDerivedArgument hasResult : Bool) : CallRoute :=
  if isVirtual || hasSymbol || isSuspendCall then
    .reject
  else if name == suspendedTokenName then
    .suspendedToken
  else if isTailResultConversionCallee name && hasDerivedArgument && hasResult then
    .forwardDerivedResult
  else
    .reject

theorem accepted_iff_exists_prefix (input : List UInt8) :
    isTailResultConversionCallee input = true ↔
      ∃ candidate ∈ conversionPrefixes, candidate.isPrefixOf input = true := by
  simp [isTailResultConversionCallee, List.any_eq_true]

theorem accepted_iff_supported_prefix (input : List UInt8) :
    isTailResultConversionCallee input = true ↔
      kkOpCastPrefix <+: input ∨
        kkUnboxPrefix <+: input ∨
        kkBoxPrefix <+: input ∨
        kkIntNarrowPrefix <+: input ∨
        kkLongNarrowPrefix <+: input := by
  simp [isTailResultConversionCallee, conversionPrefixes, List.any_eq_true, List.isPrefixOf_iff_prefix]

theorem valid_conversion_forwards :
    classifyCall (kkOpCastPrefix ++ "_static".toUTF8.toList) false false false true true = .forwardDerivedResult := by
  native_decide

theorem conversion_without_derived_argument_rejected :
    classifyCall (kkOpCastPrefix ++ "_static".toUTF8.toList) false false false false true = .reject := by
  native_decide

theorem conversion_without_result_rejected :
    classifyCall (kkOpCastPrefix ++ "_static".toUTF8.toList) false false false true false = .reject := by
  native_decide

theorem virtual_conversion_rejected :
    classifyCall kkOpCastPrefix true false false true true = .reject := by
  native_decide

theorem symbolic_conversion_rejected :
    classifyCall kkOpCastPrefix false true false true true = .reject := by
  native_decide

theorem suspend_conversion_rejected :
    classifyCall kkOpCastPrefix false false true true true = .reject := by
  native_decide

theorem suspended_token_is_tracked_even_without_result :
    classifyCall suspendedTokenName false false false false false = .suspendedToken := by
  native_decide

theorem suspended_token_requires_direct_safe_call :
    classifyCall suspendedTokenName false true false false false = .reject := by
  native_decide

theorem accepts_supported_prefix_extensions :
    isTailResultConversionCallee (kkOpCastPrefix ++ "_static".toUTF8.toList) = true ∧
      isTailResultConversionCallee (kkUnboxPrefix ++ "_int_static".toUTF8.toList) = true ∧
      isTailResultConversionCallee (kkBoxPrefix ++ "_long_nonnull".toUTF8.toList) = true ∧
      isTailResultConversionCallee (kkIntNarrowPrefix ++ "_tagged".toUTF8.toList) = true ∧
      isTailResultConversionCallee (kkLongNarrowPrefix ++ "_tagged".toUTF8.toList) = true := by
  native_decide

theorem rejects_near_misses :
    isTailResultConversionCallee "kk_op_cas".toUTF8.toList = false ∧
      isTailResultConversionCallee "kk_unbo".toUTF8.toList = false ∧
      isTailResultConversionCallee "kk_bo".toUTF8.toList = false ∧
      isTailResultConversionCallee "kk_int_narro".toUTF8.toList = false ∧
      isTailResultConversionCallee "kk_long_narro".toUTF8.toList = false ∧
      isTailResultConversionCallee [] = false := by
  native_decide

end ParserProofs.TailResultConversion
