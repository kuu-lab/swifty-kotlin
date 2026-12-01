import ParserProofs.ClosureCapturePlan

set_option warningAsError true

namespace ParserProofs.Runtime.ClosureCapturePlanFFI

@[export kswiftk_lean_parser_closure_capture_decision]
def decisionFromFlags (flags : UInt64) : UInt64 :=
  encodeCaptureDecision {
    captureCount := (flags % 65536).toNat
    captureIndex := ((flags / 65536) % 65536).toNat
  }

end ParserProofs.Runtime.ClosureCapturePlanFFI
