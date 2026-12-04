import ParserProofs.DeclarationIdentifiers

namespace ParserProofs.Runtime.DeclarationIdentifiersFFI

@[export kswiftk_lean_declaration_identifier_spans]
def identifierSpans (bytes : ByteArray) : Array (Nat × Nat) :=
  ParserProofs.DeclarationIdentifiers.scan bytes

end ParserProofs.Runtime.DeclarationIdentifiersFFI
