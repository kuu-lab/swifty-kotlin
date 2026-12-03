import ParserProofs.PrefixUnaryDispatch

namespace ParserProofs.Tests.PrefixUnaryDispatch

open ParserProofs

def bit (n : Nat) : Nat := 2 ^ n

#eval puDispatch (bit 0) 0 == puActionAnnotated
#eval puDispatch (bit 1) 0 == puActionDoubleNot
#eval puDispatch (bit 2) (bit 7) == puActionPostfixOrPrimary
#eval puDispatch (bit 2) (bit 8) == puActionPostfixOrPrimary
#eval puDispatch (bit 2) 0 == puActionLogicalNot
#eval puDispatch (bit 3) (bit 9) == puActionNegativeIntMin
#eval puDispatch (bit 3) 0 == puActionUnaryMinus
#eval puDispatch (bit 4) 0 == puActionUnaryPlus
#eval puDispatch (bit 5) 0 == puActionPrefixMutation
#eval puDispatch (bit 6) 0 == puActionPrefixMutation
#eval puDispatch 0 0 == puActionPostfixOrPrimary

theorem plusplus_selects_prefix_mutation :
    puDispatch (bit 5) 0 = puActionPrefixMutation := by
  native_decide

end ParserProofs.Tests.PrefixUnaryDispatch
