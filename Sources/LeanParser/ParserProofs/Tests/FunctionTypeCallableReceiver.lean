import ParserProofs.FunctionTypeCallableReceiver

namespace ParserProofs

-- Basic acceptance and exact close positions.
#eval decide (ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen, ftcrDoubleColon] = (true, 2))
#eval decide (ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen, ftcrQuestion, ftcrDoubleColon] = (true, 2))

-- The scan requires both a function arrow and a top-level callable-reference separator.
#eval decide (ftcrScanWords [ftcrLParen, ftcrRParen, ftcrDoubleColon] = (false, 1))
#eval decide (ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen] = (false, 2))
#eval decide (ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen, 0] = (false, 2))

-- A single nullable marker may intervene before `::`; a second one cannot.
#eval decide (ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen, ftcrQuestion, ftcrQuestion, ftcrDoubleColon] = (false, 2))

-- Arrows hidden inside type arguments or braces are expression/type noise,
-- while an arrow after the nested type argument still marks a function type.
#eval decide (ftcrScanWords [ftcrLParen, ftcrLessThan, ftcrArrow, ftcrGreaterThan, ftcrRParen, ftcrDoubleColon] = (false, 4))
#eval decide (ftcrScanWords [ftcrLParen, ftcrLessThan, ftcrArrow, ftcrGreaterThan, ftcrArrow, ftcrRParen, ftcrDoubleColon] = (true, 5))
#eval decide (ftcrScanWords [ftcrLParen, ftcrLBrace, ftcrArrow, ftcrRBrace, ftcrRParen, ftcrDoubleColon] = (false, 4))

-- Nested parentheses are part of the receiver candidate; the outer close is reported.
#eval decide (ftcrScanWords [ftcrLParen, ftcrLParen, 0, ftcrRParen, ftcrArrow, ftcrRParen, ftcrDoubleColon] = (true, 5))

-- EOF and non-parenthesized starts cannot be function-type receivers.
#eval decide (ftcrScanWords [] = (false, 0))
#eval decide (ftcrScanWords [ftcrLParen, ftcrArrow] = (false, 2))
#eval decide (ftcrScanWords [0, ftcrLParen, ftcrArrow, ftcrRParen, ftcrDoubleColon] = (false, 0))

-- Stop-position precision for representative nested candidates.
theorem ftcr_close_position_nested :
    (ftcrScanWords [ftcrLParen, ftcrLParen, 0, ftcrRParen, ftcrArrow, ftcrRParen, ftcrDoubleColon]).2 = 5 := by
  native_decide

theorem ftcr_end_at_input_without_close :
    (ftcrScanWords [ftcrLParen, ftcrArrow, 0]).2 = 3 := by
  native_decide

end ParserProofs
