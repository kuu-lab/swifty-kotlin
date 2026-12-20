import ParserProofs.LinuxMappedPaths

namespace ParserProofs.Tests.LinuxMappedPathsCases

open ParserProofs.LinuxMappedPaths

example : pathRanges "".toUTF8 = #[] := by native_decide

example :
    pathRanges "a r--p e d i /skip\na --xs e d i   /one two  \n\na r-xp e d i\t/two (deleted)".toUTF8 =
      #[(34, 44), (59, 73)] := by native_decide

end ParserProofs.Tests.LinuxMappedPathsCases
