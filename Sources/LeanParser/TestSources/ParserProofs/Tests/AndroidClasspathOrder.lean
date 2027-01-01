import ParserProofs.AndroidDIPlugins

namespace ParserProofs.Tests.AndroidClasspathOrder

open ParserProofs.AndroidXClasspath
open ParserProofs.AndroidXContextService

private def candidate : MethodRow := ⟨serviceName, compatDescriptor, true, false, false⟩

private def rows : List MethodRow :=
  [{ candidate with isStatic := false }, { candidate with isProtected := true },
   { candidate with isPackagePrivate := true }, candidate]

#guard selectCompatMethod rows == some 2
#guard observationBits rows == 1 + 2 + 4 + 16
#guard selectCompatMethod (rows.take 2) == none
#guard !multipleEligiblePresent (rows.take 3)
#guard HiltViewModel.firstMatch rows serviceName compatDescriptor true == some 2
#guard HiltViewModel.firstMatch rows serviceName compatDescriptor false == some 0
#guard HiltViewModel.firstMatch rows serviceName "other" true == none

end ParserProofs.Tests.AndroidClasspathOrder
