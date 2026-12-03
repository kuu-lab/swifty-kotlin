import ParserProofs.ClosureCapturePlan

set_option warningAsError true

namespace ParserProofs.Runtime.ClosureCapturePlanFFI

@[export kswiftk_lean_parser_closure_capture_field]
def decisionField (count index field : UInt64) : UInt64 :=
  match field with
  | 0 => UInt64.ofNat (slotCount count.toNat)
  | 1 => UInt64.ofNat (fieldOffset index.toNat)
  | _ => if validIndex ⟨count.toNat, index.toNat⟩ then 1 else 0

end ParserProofs.Runtime.ClosureCapturePlanFFI
