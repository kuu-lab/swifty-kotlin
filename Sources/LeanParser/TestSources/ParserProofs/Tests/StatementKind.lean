import ParserProofs.StatementParsingPlans

namespace ParserProofs

-- explicit control kinds preserved regardless of children
#eval decide (skEncode (skClassify 1 []) = 1)
#eval decide (skEncode (skClassify 2 [1, 2]) = 2)
#eval decide (skEncode (skClassify 3 [0]) = 3)

-- call candidate with paren child → callExpr
#eval decide (skEncode (skClassify 4 [0, 2]) = 4)

-- call candidate with block child → callExpr
#eval decide (skEncode (skClassify 4 [1]) = 4)

-- call candidate with neither → statement
#eval decide (skEncode (skClassify 4 [0, 0]) = 0)
#eval decide (skEncode (skClassify 4 []) = 0)

-- other leading kinds → statement
#eval decide (skEncode (skClassify 0 [1, 2]) = 0)
#eval decide (skEncode (skClassify 5 [1]) = 0)

-- both bits set still callExpr
#eval decide (skEncode (skClassify 4 [3]) = 4)

end ParserProofs
