import ParserProofs.SemaObjectsVisibility

namespace ParserProofs.Tests.DeprecationSeverity

open ParserProofs.DeprecationSeverity

example : chooseSeverity 2004000 levelError 7 2005000 2003000 2002000 = severityError := by native_decide
example : chooseSeverity 2004000 levelWarning 7 2004000 2003000 2002000 = severityHidden := by native_decide
example : chooseSeverity 2004000 levelWarning 1 2005000 0 0 = severityNone := by native_decide
example : chooseSeverity 2004000 levelWarning 0 0 0 0 = severityWarning := by native_decide

end ParserProofs.Tests.DeprecationSeverity
