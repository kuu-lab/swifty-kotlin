namespace ParserProofs.JVMImplicitReceiver

inductive Source where
  | contextual
  | outer
  | extensionValue
  | thisValue
  deriving DecidableEq

def candidates (memberExtension : Bool) : List Source :=
  [.contextual] ++ (if memberExtension then [] else [.outer]) ++ [.extensionValue, .thisValue]

theorem ordinary_priority :
    candidates false = [.contextual, .outer, .extensionValue, .thisValue] := rfl

theorem member_extension_priority :
    candidates true = [.contextual, .extensionValue, .thisValue] := rfl

end ParserProofs.JVMImplicitReceiver
