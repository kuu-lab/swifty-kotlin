import ParserProofs.TailResultConversion

namespace ParserProofs.Runtime.TailResultConversion

structure ScanInput where
  bytes : ByteArray
  isVirtual : Bool
  hasSymbol : Bool
  isSuspendCall : Bool
  hasDerivedArgument : Bool
  hasResult : Bool

structure ScanResult where
  route : UInt8

def routeCode (route : ParserProofs.TailResultConversion.CallRoute) : UInt8 :=
  match route with
  | .reject => 0
  | .suspendedToken => 1
  | .forwardDerivedResult => 2

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨routeCode (ParserProofs.TailResultConversion.classifyCall input.bytes.toList
    input.isVirtual input.hasSymbol input.isSuspendCall input.hasDerivedArgument input.hasResult)⟩

theorem run_matches_model (input : ScanInput) :
    (run input).route = routeCode (ParserProofs.TailResultConversion.classifyCall input.bytes.toList
      input.isVirtual input.hasSymbol input.isSuspendCall input.hasDerivedArgument input.hasResult) := rfl

end ParserProofs.Runtime.TailResultConversion
