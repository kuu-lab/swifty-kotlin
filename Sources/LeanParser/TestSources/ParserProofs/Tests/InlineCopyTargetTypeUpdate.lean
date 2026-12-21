import ParserProofs.InlineLowering
import ParserProofs.Runtime.InlineLoweringRuntime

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

#guard (ParserProofs.Runtime.InlineCopyTargetTypeUpdateFFI.run
  (input true true true false false false)).decision == 0
#guard (ParserProofs.Runtime.InlineCopyTargetTypeUpdateFFI.run
  (input true false false true false false)).decision == 1
#guard (ParserProofs.Runtime.InlineCopyTargetTypeUpdateFFI.run
  (input true false false false false false)).decision == 2

end ParserProofs.Tests.InlineCopyTargetTypeUpdate
