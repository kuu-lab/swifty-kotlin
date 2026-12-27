import ParserProofs.NullableAnyExtensionFallback

namespace ParserProofs.Runtime.NullableAnyExtensionFallback

structure DecisionResult where
  result : ParserProofs.NullableAnyExtensionFallback.Result

-- @describe scalar
def run (input : ParserProofs.NullableAnyExtensionFallback.Input) : DecisionResult :=
  ⟨ParserProofs.NullableAnyExtensionFallback.selectResult input⟩

end ParserProofs.Runtime.NullableAnyExtensionFallback
