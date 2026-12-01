import ParserProofs.CoroutineResumePlan

set_option warningAsError true

namespace ParserProofs.Runtime.CoroutineResumePlanFFI

@[export kswiftk_lean_parser_coroutine_resume_decision]
def decisionFromFlags (flags : UInt64) : UInt64 :=
  encodeDecision (decodeInput flags)

end ParserProofs.Runtime.CoroutineResumePlanFFI
