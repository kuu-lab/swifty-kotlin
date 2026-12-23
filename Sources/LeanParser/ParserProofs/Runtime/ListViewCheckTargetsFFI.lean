import ParserProofs.ListViewModificationChecks

namespace ParserProofs.Runtime.ListViewCheckTargetsFFI

open ParserProofs.ListViewCheckTargets

@[export kswiftk_lean_list_view_member_needs_check]
def memberCheck (owner member : String) : Bool :=
  memberNeedsCheck owner member

@[export kswiftk_lean_list_view_bridge_checks_itself]
def bridgeCheck (bridge : String) : Bool :=
  bridgeChecksItself bridge

@[export kswiftk_lean_list_view_argument_needs_check]
def argumentCheck (parameter : String) : Bool :=
  argumentNeedsCheck parameter

end ParserProofs.Runtime.ListViewCheckTargetsFFI
