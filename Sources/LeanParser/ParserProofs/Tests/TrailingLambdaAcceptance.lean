import ParserProofs.TrailingLambdaAcceptance

namespace ParserProofs.Tests.TrailingLambdaAcceptance

open ParserProofs

def bit (n : Nat) : Nat := 2 ^ n
def ident : Nat := bit 8
def lparen : Nat := bit 0
def rparen : Nat := bit 1
def lbrace : Nat := bit 4
def rbrace : Nat := bit 5
def lessThan : Nat := bit 6
def greaterThan : Nat := bit 7
def valKw : Nat := bit 9
def objectKw : Nat := bit 11
def funKw : Nat := bit 12
def classKw : Nat := bit 13
def tryKw : Nat := bit 15
def assign : Nat := 0
def colon : Nat := 0

#eval decide (tlaAccept [] = false)
#eval decide (tlaAccept [ident, lparen, rparen] = true)
#eval decide (tlaAccept [lparen, ident, rparen] = false)
#eval decide (tlaAccept [ident, lparen, ident, lparen, rparen, rparen] = true)
#eval decide (tlaAccept [ident, lessThan, ident, greaterThan] = true)
#eval decide (tlaAccept [lessThan, ident, greaterThan] = false)
#eval decide (tlaAccept [ident, lessThan, ident, lessThan, ident, greaterThan, greaterThan] = true)
#eval decide (tlaAccept [funKw, ident] = true)
#eval decide (tlaAccept [classKw, ident] = true)
#eval decide (tlaAccept [objectKw] = true)
#eval decide (tlaAccept [valKw, ident] = false)
#eval decide (tlaAccept [valKw, ident, assign, objectKw] = true)
#eval decide (tlaAccept [valKw, ident, assign, objectKw, colon, ident] = true)
#eval decide (tlaAccept [valKw, ident, assign, objectKw, colon, ident, lbrace, rbrace] = false)
#eval decide (tlaAccept [ident, assign, tryKw] = true)
#eval decide (tlaAccept [ident] = false)

example : tlaAccept [ident, lparen, rparen] := by native_decide
example : tlaAccept [valKw, ident] = false := by native_decide
example : tlaAccept [objectKw] := by native_decide

end ParserProofs.Tests.TrailingLambdaAcceptance
