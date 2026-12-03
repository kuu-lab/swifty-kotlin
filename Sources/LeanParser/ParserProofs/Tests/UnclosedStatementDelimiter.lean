import ParserProofs.UnclosedStatementDelimiter

namespace ParserProofs

#eval decide (usdScanWords [] = false)
#eval decide (usdScanWords [usdLParen, usdRParen] = false)
#eval decide (usdScanWords [usdLParen] = true)
#eval decide (usdScanWords [usdLBracket] = true)
#eval decide (usdScanWords [usdLBrace] = true)
#eval decide (usdScanWords [usdTemplateStart] = true)
#eval decide (usdScanWords [usdTemplateStart, usdTemplateEnd] = false)
#eval decide (usdScanWords [usdRParen, usdRBracket, usdRBrace, usdTemplateEnd] = false)
#eval decide (usdScanWords [usdLessThan, usdGreaterThan] = false)
#eval decide (usdScanWords [usdLessThan, usdLParen, usdGreaterThan] = true)
#eval decide (usdScanWords [usdLParen, usdLBrace, usdRBrace, usdRParen] = false)

theorem usd_template_close_position_consumes_full_input :
    usdScanWords [usdTemplateStart, 0, usdTemplateEnd] = false := by
  native_decide

end ParserProofs
