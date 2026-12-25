import ParserProofs.JVMJavaNominalTypePlanning

namespace ParserProofs.Tests.JVMJavaAncestryCases

open ParserProofs.JVMJavaAncestry

#guard classify #[[4], [5], [], [], [5, 5], [4], []] == #[1, 2, 4, 8, 3, 3, 0]
#guard classify #[[1], [2], [3], [0]] == #[15, 15, 15, 15]

end ParserProofs.Tests.JVMJavaAncestryCases
