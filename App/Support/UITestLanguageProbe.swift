import SwiftUI

/// UI-test-only language probe (APP-7 review fixes): an invisible 1-pt text (`NavProbeLabel`, the nav probe's element)
/// with identifier `uitest_lang_probe` whose accessibility label is `"received=<id> shown=<lang>"`: the first
/// preferred-language identifier `L10n` received (`L10n.receivedLanguage`, e.g. `fr-FR` under `-AppleLanguages
/// (fr-FR)`) and the language it shows (`L10n.language`). `test30_LanguageEnglish` reads it in its fr-FR launch, so
/// the KT Q5 English fallback is only accepted when the French preference really reached the app (an English CI
/// simulator would otherwise show English anyway). Built only with `-uitest-lang-probe on`
/// (`UITestConfig.languageProbe`), never in normal use.
enum UITestLanguageProbe {
    static let identifier: String = "uitest_lang_probe"

    /// `"received=fr-FR shown=en"`.
    static func label() -> String {
        return "received=" + L10n.receivedLanguage + " shown=" + L10n.language
    }
}

extension View {
    /// The language probe on the 「游戏」 stack host (beside the nav probe, so it stays readable on a pushed game).
    /// Built only with `-uitest-lang-probe on`.
    @ViewBuilder
    func languageProbe(enabled: Bool) -> some View {
        if enabled {
            self.background(alignment: Alignment.topLeading) {
                NavProbeLabel(text: UITestLanguageProbe.label(), identifier: UITestLanguageProbe.identifier)
            }
        } else {
            self
        }
    }
}
