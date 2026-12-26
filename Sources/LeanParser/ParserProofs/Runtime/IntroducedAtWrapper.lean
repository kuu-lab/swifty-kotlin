import ParserProofs.InlineGenericTypePlans

set_option warningAsError true

namespace ParserProofs.Runtime.IntroducedAtWrapper

open ParserProofs.IntroducedAtWrapper

structure WrapperInput where
  words : Array UInt64
  parameterCount : UInt64
  valueCount : UInt64
  reifiedCount : UInt64
  isInline : Bool
  preservesDefaults : Bool
  defaultCount : UInt64
  varargCount : UInt64
  nonLocalReturnCount : UInt64
  unsafeVarianceCount : UInt64

structure WrapperResult where
  valid : Bool
  prefixCount : UInt64
  valueEnd : UInt64
  metadata : Array UInt64

def encodeMetadata (metadata : ParameterMetadata) : UInt64 :=
  (if metadata.hasDefault then 1 else 0) +
  (if metadata.isVararg then 2 else 0) +
  (if metadata.allowsNonLocalReturn then 4 else 0) +
  (if metadata.hasUnsafeVarianceEntry then 8 else 0)

-- @describe word
def run (input : WrapperInput) : WrapperResult := Id.run do
  let valueCount := input.valueCount.toNat
  let some slots := layout input.parameterCount.toNat valueCount input.reifiedCount.toNat input.isInline
    | return ⟨false, 0, 0, #[]⟩
  let defaultEnd := input.defaultCount.toNat
  let varargEnd := defaultEnd + input.varargCount.toNat
  let nonLocalReturnEnd := varargEnd + input.nonLocalReturnCount.toNat
  if input.words.size < nonLocalReturnEnd then
    return ⟨false, 0, 0, #[]⟩
  let retainedIndices := (input.words.extract nonLocalReturnEnd input.words.size).map UInt64.toNat
  if !retainedIndices.all (· < valueCount) then
    return ⟨false, 0, 0, #[]⟩
  let flags := fun start stop => (input.words.extract start stop).map (· == 1)
  let metadata : Metadata := ⟨flags 0 defaultEnd, flags defaultEnd varargEnd,
    flags varargEnd nonLocalReturnEnd, input.unsafeVarianceCount.toNat⟩
  let projected := project metadata input.preservesDefaults retainedIndices
  return ⟨true, slots.prefixCount.toUInt64, slots.valueEnd.toUInt64, projected.map encodeMetadata⟩

end ParserProofs.Runtime.IntroducedAtWrapper
