import ParserProofs.OptInMarkerNames

namespace ParserProofs.Runtime.OptInMarkerNames

-- Swift passes normalized arguments separated by ';'. Captures contain only ASCII
-- identifier characters and dots, so newline separates the output names.
@[export kswiftk_lean_opt_in_marker_names]
def run (text : String) : String :=
  "\n".intercalate (ParserProofs.OptInMarkerNames.markerNames text).toList

end ParserProofs.Runtime.OptInMarkerNames
