import ParserProofs.FrontendControlFlow

namespace ParserProofs.Tests.ForHeaderBoundary

open ParserProofs

def inKeyword : Nat := 2 ^ 0
def lparen : Nat := 2 ^ 1
def rparen : Nat := 2 ^ 2
def comma : Nat := 2 ^ 8

#eval fhScanForHeaderBoundary [inKeyword] == { stop := .inKeyword, stopOffset := 0, commaOffsets := [] }
#eval fhScanForHeaderBoundary [lparen, inKeyword, rparen, inKeyword] == { stop := .inKeyword, stopOffset := 3, commaOffsets := [] }
#eval fhScanForHeaderBoundary [comma, 0, inKeyword] == { stop := .inKeyword, stopOffset := 2, commaOffsets := [0] }
#eval fhScanForHeaderBoundary [lparen, comma, rparen, rparen] == { stop := .rparen, stopOffset := 3, commaOffsets := [] }
#eval fhScanForHeaderBoundary [rparen, inKeyword] == { stop := .rparen, stopOffset := 0, commaOffsets := [] }

end ParserProofs.Tests.ForHeaderBoundary
