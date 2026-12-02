import ParserProofs.WhenCoverage

set_option warningAsError true

namespace WhenCoverage.FFI

@[export kswiftk_lean_when_coverage_from_lists]
def fromLists (candidates covered : List Nat) (hasElse : UInt8) : IO UInt64 := do
  return if WhenCoverage.isExhaustive (hasElse != 0) candidates covered then 1 else 0

end WhenCoverage.FFI
