import ParserProofs.ObjectLiteralMemberRanges

namespace ParserProofs.Tests.ObjectLiteralMemberRanges

open ParserProofs

def r (s e : Nat) : OMRange := { startIndex := s, endIndex := e }

#eval omObjectLiteralMemberRanges [20, 1, 5, 6, 8] [r 0 4, r 4 5] == [r 0 5]
#eval omObjectLiteralMemberRanges [17, 5, 20, 6, 20 + 512, 20] [r 0 4, r 4 6] == [r 0 6]
#eval omObjectLiteralMemberRanges [20, 20] [r 0 1, r 1 2] == [r 0 1, r 1 2]
#eval omNeedsBraceContinuation [20, 15, 0] == true
#eval omNeedsBraceContinuation [20, 1, 5, 6] == true
#eval omNeedsBraceContinuation [20, 1, 5, 6, 8] == false
#eval omIsDanglingContextClause [18, 20, 17, 5, 20, 6, 20 + 512] == true
#eval omIsDanglingContextClause [17, 5, 20] == false
#eval omIsDanglingContextClause [20 + 512, 17, 5, 6] == true

end ParserProofs.Tests.ObjectLiteralMemberRanges
