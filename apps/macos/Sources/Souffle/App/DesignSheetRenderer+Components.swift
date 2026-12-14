import SwiftUI

extension DesignSheetRenderer {
    /// Chaque composant partagé, dans chacun de ses états, tel que l'app le dessine.
    static func renderComponents(to directory: URL) throws {
        try renderButtons(to: directory)
        try renderChoices(to: directory)
        try renderRows(to: directory)
    }

    private static func renderButtons(to directory: URL) throws {
        try write(Button("Continuer") {}.buttonStyle(PrimaryButtonStyle()), "button-primary", to: directory)
        try write(Button("Continuer") {}.buttonStyle(PrimaryButtonStyle()).disabled(true), "button-primary-disabled", to: directory)
        try write(Button("Plus tard") {}.buttonStyle(SecondaryButtonStyle()), "button-secondary", to: directory)
        try write(Button("Plus tard") {}.buttonStyle(SecondaryButtonStyle()).disabled(true), "button-secondary-disabled", to: directory)
        try write(Button("Ouvrir les réglages") {}.buttonStyle(SecondaryButtonStyle(size: .row)), "button-row", to: directory)
        try write(Button("Tout effacer") {}.buttonStyle(SecondaryButtonStyle(size: .row, destructive: true)), "button-row-destructive", to: directory)
        try write(CopyTextButton(text: ""), "button-copy", to: directory)
        try write(Tag(text: "Google Meet"), "tag-neutral", to: directory)
        try write(Tag(text: "Compte rendu prêt", style: .lime), "tag-lime", to: directory)
        try write(Tag(text: "En cours", style: .red, icon: "circle.fill"), "tag-red", to: directory)
        try write(Tag(text: "Interrompue", style: .amber), "tag-amber", to: directory)
        try write(MadeInFranceBadge(), "badge-france", to: directory)
        for (name, size) in [("small", Keycap.Size.small), ("large", .large)] {
            try write(Keycap(label: "fn", size: size), "keycap-\(name)", to: directory)
            try write(Keycap(label: "fn", size: size, pressed: true), "keycap-\(name)-pressed", to: directory)
        }
    }

    private static func renderChoices(to directory: URL) throws {
        try write(Toggle("", isOn: .constant(true)).toggleStyle(.souffle), "switch-on", to: directory)
        try write(Toggle("", isOn: .constant(false)).toggleStyle(.souffle), "switch-off", to: directory)
        try write(HStack(spacing: 8) {
            KeyChoice(label: "fn", selected: true) {}
            KeyChoice(label: "⌥ droite", selected: false) {}
            KeyChoice(label: "⌘ droite", selected: false) {}
        }, "key-choice", to: directory)
        try write(SectionSwitcher(sections: SettingsSection.allCases, selection: .constant(.dictation)), "section-switcher", to: directory)
        try write(TextSwitcher(choices: [(0, "Mes notes", .pen), (1, "En direct", .voice), (2, "Questions", .bubble)], selection: 0) { _ in }, "text-switcher", to: directory)
        try write(TabSizeChoice(selection: .large) { _ in }, "tab-size-choice", to: directory)
        try write(HStack(spacing: 12) {
            ChoiceCard(title: "Naturel", detail: "Votre phrase, sans les hésitations.", selected: true) {}
            ChoiceCard(title: "Soigné", detail: "Pour un mail ou un document.", selected: false) {}
        }.frame(width: 440), "choice-card", to: directory)
        try write(SearchField(placeholder: "Rechercher une réunion", text: .constant("")).frame(width: 300), "search-field", to: directory)
        try write(SearchField(placeholder: "", text: .constant("devis"), resultCount: 3).frame(width: 300), "search-field-filled", to: directory)
    }

    private static func renderRows(to directory: URL) throws {
        try write(RowGroup {
            SettingToggle(title: "Couper le son pendant la dictée", detail: "La musique et les vidéos se taisent quand vous parlez, puis reprennent.",
                          isOn: .constant(true))
            RowDivider()
            SettingRow(title: "Accessibilité", detail: "Pour écrire dans vos apps.") {
                Button("Ouvrir les réglages") {}.buttonStyle(SecondaryButtonStyle(size: .row))
            }
        }.frame(width: 620), "row-group", to: directory)
        try write(SettingWarning(message: "Le son du Mac semble bloqué\u{00A0}: les autres participants ne seront pas transcrits.",
                                 button: ("Ouvrir les réglages", {})).frame(width: 620), "setting-warning", to: directory)
        try write(HStack(spacing: PaneLayout.cardSpacing) {
            StatCard(label: "Mots cette semaine", number: 664, caption: "24 dictées", highlighted: true)
            StatCard(label: "Dictées", number: 24, caption: "cette semaine")
        }.frame(width: 460, height: 150), "stat-card", to: directory)
        // Du texte seul : `OffscreenWindow` n'en dessine rien, `ImageRenderer` oui.
        try ScreenRenderer.writePiece(PaneHeader(title: "Réunions", subtitle: "Vos appels, gardés sur ce Mac.").padding(6),
                                      name: "component-pane-header", to: directory)
        try write(VStack(alignment: .leading, spacing: 4) {
            Text("Son du Mac autorisé").font(AppFont.font(15, .semibold))
            Text("Les autres participants sont bien enregistrés.").font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
        }.padding(20).frame(width: 440, alignment: .leading).surfaceCard(highlighted: true), "surface-card", to: directory)
    }

    /// Une marge autour, pour les ombres.
    private static func write(_ view: some View, _ name: String, to directory: URL) throws {
        try ScreenRenderer.write(view.padding(6), name: "component-\(name)", to: directory)
    }
}
