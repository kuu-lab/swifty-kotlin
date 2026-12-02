import ParserProofs.ThrownChannelPlan

namespace ParserProofs.Runtime.ThrownChannelPlanFFI

open ParserProofs.ThrownChannelPlan

@[export kswiftk_lean_parser_thrown_slot_plan]
def planCode (hasSlot hasResult hasCopyTarget : Bool) : UInt8 :=
  match plan hasSlot hasResult hasCopyTarget with
  | .missingSlot => 0
  | .storeResult => 1
  | .storeCopyTarget => 2
  | .branchOnNonzero => 3

end ParserProofs.Runtime.ThrownChannelPlanFFI
