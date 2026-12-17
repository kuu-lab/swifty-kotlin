import ParserProofs.StringLiteralToTemplate

namespace ParserProofs.Runtime.StringTemplateConversion

open ParserProofs.StringTemplateLowering

structure Input where
  hasType : Bool
  exactString : Bool
  stringBase : Bool
  nullable : Bool

structure Result where
  kind : Conversion

-- @describe word
def run (input : Input) : Result :=
  ⟨conversion input.hasType input.exactString input.stringBase input.nullable⟩

end ParserProofs.Runtime.StringTemplateConversion
