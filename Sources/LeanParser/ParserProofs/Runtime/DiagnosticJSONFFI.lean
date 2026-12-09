import ParserProofs.DiagnosticJSON

namespace ParserProofs.Runtime.DiagnosticJSONFFI

@[export kswiftk_lean_diagnostic_json_quote]
def quote (text : String) : String :=
  DiagnosticJSON.quote text

end ParserProofs.Runtime.DiagnosticJSONFFI
