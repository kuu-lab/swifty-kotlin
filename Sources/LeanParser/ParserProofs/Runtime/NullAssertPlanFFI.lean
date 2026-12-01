import ParserProofs.NullAssertPlan

set_option warningAsError true

namespace ParserProofs.Runtime.NullAssertPlanFFI

@[export kswiftk_lean_parser_nullassert_decision]
def decisionFromFlags (flags : UInt64) : UInt64 :=
  encodeNullAssertDecision (decodeNullAssertInput flags)

end ParserProofs.Runtime.NullAssertPlanFFI
