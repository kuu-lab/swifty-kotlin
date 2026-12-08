import ParserProofs.EntryPointArgumentShape

namespace ParserProofs.Runtime.EntryPointArgumentShape

open ParserProofs.EntryPointArgumentShape

structure Decision where
  accepted : Bool
  takesArguments : Bool

-- @describe word
def run (input : Input) : Decision :=
  match resolve input with
  | some .noArguments => ⟨true, false⟩
  | some .stringArray => ⟨true, true⟩
  | none => ⟨false, false⟩

end ParserProofs.Runtime.EntryPointArgumentShape
