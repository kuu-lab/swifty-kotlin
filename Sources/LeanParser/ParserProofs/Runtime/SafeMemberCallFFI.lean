import ParserProofs.SafeMemberCall

set_option warningAsError true

namespace ParserProofs.Runtime.SafeMemberCallFFI

open ParserProofs

/-- Input bits: 0 lateinit form, 1 scope function, 2 no args, 3 const callee,
    4 receiver non-nullable. Output: 0 lateinit, 1 scope, 2 constFold, 3 default. -/
@[export kswiftk_lean_safe_member_call_strategy]
def strategy (flags : UInt64) : UInt64 :=
  let bit (n : UInt64) := (flags / n) % 2 == 1
  match selectStrategy (bit 1) (bit 2) (bit 4) (bit 8) (bit 16) with
  | .lateinitIsInitialized => 0
  | .scopeFunction => 1
  | .constFold => 2
  | .defaultDispatch => 3

end ParserProofs.Runtime.SafeMemberCallFFI
