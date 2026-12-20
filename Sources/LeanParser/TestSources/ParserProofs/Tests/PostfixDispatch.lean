import ParserProofs.FrontendOperators

namespace ParserProofs

-- token-code regression table for the Swift/Lean boundary
#eval decide (pfDispatchWords 6 80 80 = .call)
#eval decide (pfDispatchWords 8 80 80 = .indexedAccess)
#eval decide (pfDispatchWords 4 80 80 = .memberAccess)
#eval decide (pfDispatchWords 24 80 80 = .safeMemberAccess)
#eval decide (pfDispatchWords 1 80 80 = .typeArguments)
#eval decide (pfDispatchWords 23 80 80 = .nullableReference)
#eval decide (pfDispatchWords 10 80 80 = .trailingLambda)
#eval decide (pfDispatchWords 2001 80 80 = .incrementDecrement)
#eval decide (pfDispatchWords 2002 80 80 = .incrementDecrement)
#eval decide (pfDispatchWords 31 80 80 = .nullAssert)
#eval decide (pfDispatchWords 25 80 80 = .callableReference)

-- identifier(19) + label bit(1024), then `@` (3), then `{` (10)
#eval decide (pfDispatchWords (19 + 1024) 3 10 = .labeledTrailingLambda)
#eval decide (pfDispatchWords (19 + 1024) 80 80 = .stop)
#eval decide (pfDispatchWords (19 + 1024) 3 80 = .stop)

-- non-suffix heads stop
#eval decide (pfDispatchWords 29 80 80 = .stop) -- semicolon
#eval decide (pfDispatchWords 18 80 80 = .stop) -- eof
#eval decide (pfDispatchWords 35 80 80 = .stop) -- plus
#eval decide (pfDispatchWords 80 80 80 = .stop) -- missing lookahead

-- legacy start predicate keeps the exact old token set
#eval decide (pfIsSuffixStart .typeArguments)
#eval decide (pfIsSuffixStart .call)
#eval decide (pfIsSuffixStart .trailingLambda)
#eval decide (pfIsSuffixStart .indexedAccess)
#eval decide (pfIsSuffixStart .incrementDecrement)
#eval decide (pfIsSuffixStart .nullAssert)
#eval decide (pfIsSuffixStart .callableReference)
#eval decide (pfIsSuffixStart .memberAccess)
#eval decide (pfIsSuffixStart .safeMemberAccess)
#eval decide (!pfIsSuffixStart .nullableReference)
#eval decide (!pfIsSuffixStart .labeledTrailingLambda)
#eval decide (!pfIsSuffixStart .stop)

end ParserProofs
