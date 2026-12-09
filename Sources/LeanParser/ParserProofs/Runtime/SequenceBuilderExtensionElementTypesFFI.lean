import ParserProofs.SequenceBuilderExtensionElementTypes

set_option warningAsError true

namespace ParserProofs.Runtime.SequenceBuilderExtensionElementTypesFFI

@[export kswiftk_lean_sequence_builder_extension_element_types]
def fromWords (builder : Nat) (words : Array Nat) : IO (Array Nat) := do
  match ParserProofs.SequenceBuilderExtensionElementTypes.decodeEvents words.toList with
  | some events => pure (ParserProofs.SequenceBuilderExtensionElementTypes.sequenceBuilderElementTypes builder events).toArray
  | none => throw (IO.userError "Invalid sequence builder element inference input")

end ParserProofs.Runtime.SequenceBuilderExtensionElementTypesFFI
