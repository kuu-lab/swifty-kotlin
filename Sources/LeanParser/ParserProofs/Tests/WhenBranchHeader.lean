import ParserProofs.FrontendControlFlow

namespace ParserProofs.Tests.WhenBranchHeader

open ParserProofs

def bit (n : Nat) : Nat := 2 ^ n
def ident : Nat := bit 36 + bit 38
def newlineIdent : Nat := ident + bit 39
def arrow : Nat := bit 9
def ifKeyword : Nat := bit 35 + bit 38
def elseKeyword : Nat := bit 34
def semicolon : Nat := bit 8

#eval whStartsBranchHeader [ident, arrow] == true
#eval whStartsBranchHeader [newlineIdent, arrow] == true
#eval whStartsBranchHeader [ident, newlineIdent, arrow] == false
#eval whStartsBranchHeader [ident, bit 20 + bit 39, arrow] == true
#eval whStartsBranchHeader [elseKeyword, arrow] == true
#eval whStartsBranchHeader [elseKeyword, ifKeyword, ident, arrow] == true
#eval whStartsBranchHeader [elseKeyword, ifKeyword, ident, semicolon] == false
#eval whStartsBranchHeader [ident, bit 0, arrow, bit 1, arrow] == true

theorem guarded_else_arrow_accepted :
    whStartsBranchHeader [elseKeyword, ifKeyword, ident, arrow] = true := by
  native_decide

theorem newline_without_continuation_rejected :
    whStartsBranchHeader [ident, newlineIdent, arrow] = false := by
  native_decide

end ParserProofs.Tests.WhenBranchHeader
