import SwiftUI
import SouffleCore

/// Barre latérale de la fenêtre principale. Repliée, elle ne garde que les icônes (le nom de l'onglet passe en
/// infobulle) ; elle se replie et se déplie avec un ressort.
struct HomeSidebar: View {
    static let expandedWidth: CGFloat = 240
    static let collapsedWidth: CGFloat = 76

    @Bindable var model: HomeModel

    var body: some View {
        let collapsed = model.sidebarCollapsed
        // La carte de la semaine et la ligne de mise à jour ne tiennent pas ensemble dans la plus petite fenêtre : la carte
        // laisse alors son bouton, qui reste dans Réglages, Compte.
        let isCrowded = !collapsed && UpdateNotice.shared.version != nil && model.freeWeek != nil
        VStack(alignment: .leading, spacing: !collapsed && model.freeWeek != nil ? 18 : 24) {
            HStack(spacing: 10) {
                Image(nsImage: LogoImage.appIcon(size: 64)).resizable().frame(width: 34, height: 34)
                if !collapsed {
                    Text("souffle").headline(21).transition(.opacity)
                }
            }
            .padding(.top, 40)
            .padding(.horizontal, 6)

            VStack(alignment: .leading, spacing: 2) {
                ForEach(model.visibleTabs, id: \.self) { tab in
                    tabButton(tab, collapsed: collapsed)
                }
            }
            Spacer(minLength: 0)
            if !collapsed, model.isCardRefused {
                CardRefusedCard(billing: model.billing).transition(.opacity)
            } else if !collapsed, let week = model.freeWeek {
                FreeWeekCard(week: week, seeOffers: model.billing.isOpen && !isCrowded ? { model.offers.open(.asked) } : nil).transition(.opacity)
            }
            VStack(alignment: .leading, spacing: 2) {
                if let version = UpdateNotice.shared.version {
                    UpdateRow(version: version, collapsed: collapsed, hoveredRow: $model.hoveredRow, open: UpdateNotice.shared.openPage)
                        .padding(.bottom, 4).transition(.opacity)
                }
                row("Votre avis", selected: false, collapsed: collapsed, action: model.feedback.open) {
                    LineIconView(icon: .bubble, size: 20)
                }
                ForEach(HomeModel.Tab.secondary, id: \.self) { tab in
                    tabButton(tab, collapsed: collapsed)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 24)
        .frame(width: collapsed ? Self.collapsedWidth : Self.expandedWidth, alignment: .leading)
        .frame(maxHeight: .infinity)
        .background(Theme.surface)
    }

    private func tabButton(_ tab: HomeModel.Tab, collapsed: Bool) -> some View {
        let selected = model.tab == tab
        return row(tab.title, selected: selected, collapsed: collapsed) {
            model.open(tab)
        } icon: {
            // L'icône rebondit et se remplit de citron quand on choisit l'onglet.
            AnimationView(animation: tab.icon, playback: .toggle(on: selected))
        }
    }

    private func row(_ title: String, selected: Bool, collapsed: Bool, action: @escaping () -> Void,
                     @ViewBuilder icon: () -> some View) -> some View {
        let bubble = collapsed && model.hoveredRow == title
        return Button(action: action) {
            HStack(spacing: 10) {
                icon().frame(width: 22, height: 22)
                if !collapsed {
                    Text(title).lineLimit(1).transition(.opacity)
                }
            }
                .font(AppFont.font(14, selected ? .semibold : .medium))
                .foregroundStyle(selected ? Theme.ink : Theme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 12).fill(selected ? Color.white : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { model.hoveredRow = title } else if model.hoveredRow == title { model.hoveredRow = nil }
        }
        // Barre repliée : le nom de l'onglet glisse dans une petite bulle, à droite de l'icône, tout de suite.
        .overlay(alignment: .leading) {
            if bubble {
                TabBubble(title: title)
                    .offset(x: 52)
                    .transition(.opacity.combined(with: .offset(x: -6)))
            }
        }
        .animation(.spring(duration: 0.25, bounce: 0.2), value: bubble)
        .zIndex(bubble ? 1 : 0)
        .accessibilityLabel(title)
    }
}

/// Le nom d'un onglet, dans une bulle sombre, quand la barre est repliée.
struct TabBubble: View {
    let title: String

    var body: some View {
        Text(title)
            .font(AppFont.font(13, .semibold))
            .foregroundStyle(Color.white)
            .fixedSize()
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Capsule().fill(Theme.ink))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            .allowsHitTesting(false)
    }
}

/// Bouton à côté des boutons de la fenêtre : replie ou déplie la barre latérale (⌃⌘S, le raccourci de macOS).
struct SidebarToggle: View {
    @Bindable var model: HomeModel

    var body: some View {
        Button {
            withAnimation(.spring(duration: 0.4, bounce: 0.18)) { model.sidebarCollapsed.toggle() }
        } label: {
            LineIconView(icon: .sidebar, size: 18)
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 28, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("s", modifiers: [.control, .command])
        .help(model.sidebarCollapsed ? "Afficher la barre latérale (⌃⌘S)" : "Masquer la barre latérale (⌃⌘S)")
        .accessibilityLabel(model.sidebarCollapsed ? "Afficher la barre latérale" : "Masquer la barre latérale")
    }
}
