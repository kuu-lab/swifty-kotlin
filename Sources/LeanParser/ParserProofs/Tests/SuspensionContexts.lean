import ParserProofs.SuspensionContexts

namespace ParserProofs.Tests.SuspensionContexts

open ParserProofs.SuspensionContexts

private def inlinePlain : LambdaFacts := { suppliesSuspension := false, inheritsInline := true }
private def nonInlinePlain : LambdaFacts := { suppliesSuspension := false, inheritsInline := false }
private def suspendInline : LambdaFacts := { suppliesSuspension := true, inheritsInline := true }
private def suspendNonInline : LambdaFacts := { suppliesSuspension := true, inheritsInline := false }

example : allowsSuspension true [] = true := by native_decide
example : allowsSuspension false [] = false := by native_decide
example : allowsSuspension true [inlinePlain] = true := by native_decide
example : allowsSuspension false [inlinePlain] = false := by native_decide
example : allowsSuspension true [nonInlinePlain] = false := by native_decide
example : allowsSuspension false [nonInlinePlain, suspendInline] = true := by native_decide
example : allowsSuspension true [suspendNonInline, nonInlinePlain] = false := by native_decide
example : allowsSuspension false [nonInlinePlain, inlinePlain, suspendNonInline, inlinePlain] = true := by native_decide
example : allowsSuspension true [suspendInline, inlinePlain, nonInlinePlain, inlinePlain] = false := by native_decide

end ParserProofs.Tests.SuspensionContexts
