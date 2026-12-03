import ParserProofs.FlatStringReturn

set_option warningAsError true

namespace ParserProofs.Runtime.FlatStringReturnFFI

open ParserProofs

/-- Input bit 0: result type is the string aggregate. Bit 1: a bridge exists.
    Output: 0 = store aggregate, 1 = bridge to raw, 2 = failure. -/
@[export kswiftk_lean_flat_string_return_mode]
def mode (flags : UInt64) : UInt64 :=
  let resultIsAggregate := flags % 2 == 1
  let bridgeable := (flags / 2) % 2 == 1
  match restoreMode resultIsAggregate bridgeable with
  | .aggregate => 0
  | .bridged => 1
  | .failure => 2

end ParserProofs.Runtime.FlatStringReturnFFI
