import ParserProofs.ValueClassReadPlan

set_option warningAsError true

namespace ParserProofs.Runtime.ValueClassReadPlanFFI

open ParserProofs.ValueClassReadPlan

@[export kswiftk_lean_parser_valueclass_read_plan]
def planFromFlags (flags : UInt64) : UInt64 :=
  encodePlan (decodeInput flags)

end ParserProofs.Runtime.ValueClassReadPlanFFI
