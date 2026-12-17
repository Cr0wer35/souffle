import AppKit

extension NSWindow {
    /// Les écrans de Souffle sont dessinés pour le thème clair : en mode sombre, les textes sans couleur explicite (un
    /// champ de saisie, par exemple) passeraient en blanc sur blanc. À appeler pour toute fenêtre et tout panneau ; le
    /// menu de la barre, lui, suit le Mac.
    func useBrandAppearance() {
        appearance = NSAppearance(named: .aqua)
    }
}
