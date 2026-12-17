import ParserProofs.StringLiteralToTemplate

namespace ParserProofs.Runtime.StringTemplateConversion

open ParserProofs.StringTemplateLowering

structure Input where
  hasType : Bool
  exactString : Bool
  stringBase : Bool
  nullable : Bool

structure Result where
  kind : UInt64

-- @describe word
def run (input : Input) : Result := ⟨
  match conversion input.hasType input.exactString input.stringBase input.nullable with
  | .identity => 0
  | .nullableString => 1
  | .runtime => 2
⟩

end ParserProofs.Runtime.StringTemplateConversion
