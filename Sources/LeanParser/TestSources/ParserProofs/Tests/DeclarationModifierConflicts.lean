import ParserProofs.DeclarationModifierConflicts

namespace ParserProofs.Tests.DeclarationModifierConflicts

open ParserProofs.DeclarationModifierConflicts

example :
    emissions .member
      (fun modifier => [.abstract, .final, .openModifier, .privateModifier].contains modifier)
      (fun modifier => modifier != .privateModifier) =
        [(.abstract, .final), (.final, .abstract), (.openModifier, .final),
          (.privateModifier, .openModifier)] := by decide

example :
    emissions .member (fun modifier => [.abstract, .final, .openModifier].contains modifier)
      (fun _ => true) = [(.final, .abstract), (.openModifier, .final)] := by decide

end ParserProofs.Tests.DeclarationModifierConflicts
