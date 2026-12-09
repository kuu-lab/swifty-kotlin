import ParserProofs.InlineCopyTargetTypeUpdate

namespace ParserProofs.Tests.InlineCopyTargetTypeUpdate

open ParserProofs.InlineCopyTargetTypeUpdate

private def input (placeholder sourceUnit returnMatch targetExists targetTyped targetMatchesSource : Bool) : Input :=
  { isUnitPlaceholder := placeholder, sourceIsUnit := sourceUnit,
    sourceMatchesInlineReturn := returnMatch, targetHasExpression := targetExists,
    targetHasType := targetTyped,
    targetTypeMatchesSource := targetMatchesSource }

#guard decide (input true true true false false false) == .keep
#guard decide (input true false false false false false) == .rebindTarget
#guard decide (input true false false true false false) == .setTargetType
#guard decide (input true false false true true false) == .rebindTarget
#guard decide (input true false false true true true) == .rebindTarget
#guard decide (input false false true false false false) == .rebindTarget
#guard decide (input false false true true false false) == .setTargetType
#guard decide (input false false true true true false) == .rebindTarget
#guard decide (input false false true true true true) == .keep
#guard decide (input false false false false false false) == .keep

end ParserProofs.Tests.InlineCopyTargetTypeUpdate
