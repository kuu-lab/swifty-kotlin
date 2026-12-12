import ParserProofs.FrontendExpressionsClosures

namespace ParserProofs.Tests.AnonymousFunctionStart

open ParserProofs

def bit (n : Nat) : Nat := 2 ^ n
def funKeyword : Nat := bit 0
def lparen : Nat := bit 1
def rparen : Nat := bit 2
def lessThan : Nat := bit 5
def greaterThan : Nat := bit 6
def dot : Nat := bit 7
def identifier : Nat := bit 13

#eval afStartsAnonymousFunction [funKeyword, lparen] == true
#eval afStartsAnonymousFunction [funKeyword, identifier, lparen] == false
#eval afStartsAnonymousFunction [funKeyword, lessThan, identifier, greaterThan, lparen] == true
#eval afStartsAnonymousFunction [funKeyword, dot, lparen] == true
#eval afStartsAnonymousFunction [funKeyword, bit 11, lparen] == false
#eval afStartsAnonymousFunction [funKeyword, rparen, greaterThan, lparen] == false
#eval afStartsAnonymousFunction [identifier, lparen] == false
#eval afStartsAnonymousFunction [funKeyword, lparen, identifier, rparen, dot, lparen] == true
#eval afStartsAnonymousFunction [funKeyword, lparen, identifier, rparen, dot, identifier, lparen] == false
#eval afStartsAnonymousFunction [funKeyword, lessThan, identifier, greaterThan, lparen, identifier, rparen, bit 14, dot, identifier, lparen] == false

theorem generic_parameter_list_accepted :
    afStartsAnonymousFunction [funKeyword, lessThan, identifier, greaterThan, lparen] = true := by
  native_decide

theorem named_declaration_rejected :
    afStartsAnonymousFunction [funKeyword, identifier, lparen] = false := by
  native_decide

end ParserProofs.Tests.AnonymousFunctionStart
