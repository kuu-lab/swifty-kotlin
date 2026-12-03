import ParserProofs.PostfixDispatch

set_option warningAsError true

namespace ParserProofs.Runtime.PostfixDispatchFFI

open ParserProofs.PostfixDispatch

@[export kswiftk_lean_postfix_dispatch]
def postfixDispatchFFI (current next second : UInt8) : UInt8 :=
  UInt8.ofNat (dispatchCode (postfixDispatch
    (inputFromCode current.toNat) (inputFromCode next.toNat) (inputFromCode second.toNat)))

@[export kswiftk_lean_postfix_suffix_start]
def postfixSuffixStartFFI (current : UInt8) : UInt8 :=
  if isPostfixSuffixStart (inputFromCode current.toNat) then 1 else 0

end ParserProofs.Runtime.PostfixDispatchFFI
