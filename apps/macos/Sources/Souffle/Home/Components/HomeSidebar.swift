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
        VStack(alignment: .leading, spacing: 24) {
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
            Spacer()
            VStack(alignment: .leading, spacing: 2) {
                ForEach(HomeModel.Tab.secondary, id: \.self) { tab in
                    tabButton(tab, collapsed: collapsed)
                }
            }
            ShortcutChip(key: model.dictationKey, collapsed: collapsed) { model.openSettings(.dictation) }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 24)
        .frame(width: collapsed ? Self.collapsedWidth : Self.expandedWidth, alignment: .leading)
        .frame(maxHeight: .infinity)
        .background(Theme.surface)
    }

    private func tabButton(_ tab: HomeModel.Tab, collapsed: Bool) -> some View {
        let selected = model.tab == tab
        let bubble = collapsed && model.hoveredTab == tab
        return Button {
            model.tab = tab
        } label: {
            HStack(spacing: 10) {
                // L'icône rebondit et se remplit de citron quand on choisit l'onglet.
                AnimationView(animation: tab.icon, playback: .toggle(on: selected))
                    .frame(width: 22, height: 22)
                if !collapsed {
                    Text(tab.title).lineLimit(1).transition(.opacity)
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
            if inside { model.hoveredTab = tab } else if model.hoveredTab == tab { model.hoveredTab = nil }
        }
        // Barre repliée : le nom de l'onglet glisse dans une petite bulle, à droite de l'icône, tout de suite.
        .overlay(alignment: .leading) {
            if bubble {
                TabBubble(title: tab.title)
                    .offset(x: 52)
                    .transition(.opacity.combined(with: .offset(x: -6)))
            }
        }
        .animation(.spring(duration: 0.25, bounce: 0.2), value: bubble)
        .zIndex(bubble ? 1 : 0)
        .accessibilityLabel(tab.title)
    }
}

/// Le nom d'un onglet, dans une bulle sombre, quand la barre est repliée.
private struct TabBubble: View {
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

/// En bas de la barre : la touche de dictée. Un clic ouvre les Réglages, où elle se change.
private struct ShortcutChip: View {
    let key: DictationKey
    let collapsed: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Keycap(label: key.label)
                if !collapsed {
                    Text("maintenir pour dicter").font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
                        .lineLimit(1).transition(.opacity)
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Touche de dictée\u{00A0}: maintenez-la pour dicter. Cliquez pour la changer.")
        .accessibilityLabel("Touche de dictée\u{00A0}: \(key.label). Ouvrir les réglages.")
    }
}

/// Bouton à côté des boutons de la fenêtre : replie ou déplie la barre latérale (⌃⌘S, le raccourci de macOS).
struct SidebarToggle: View {
    @Bindable var model: HomeModel

    var body: some View {
        Button {
            withAnimation(.spring(duration: 0.4, bounce: 0.18)) { model.sidebarCollapsed.toggle() }
        } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 14, weight: .medium))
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
