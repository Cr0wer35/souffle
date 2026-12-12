import SwiftUI

struct HomeSidebar: View {
    @Bindable var model: HomeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 10) {
                Image(nsImage: LogoImage.appIcon(size: 64)).resizable().frame(width: 34, height: 34)
                Text("souffle").headline(21)
            }
            .padding(.top, 40)
            .padding(.horizontal, 6)

            VStack(alignment: .leading, spacing: 2) {
                ForEach(HomeModel.Tab.primary, id: \.self) { tab in
                    tabButton(tab)
                }
            }
            Spacer()
            VStack(alignment: .leading, spacing: 2) {
                ForEach(HomeModel.Tab.secondary, id: \.self) { tab in
                    tabButton(tab)
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "keyboard").foregroundStyle(Theme.secondaryText)
                Text("Maintenez \(model.dictationKey.label) pour dicter").font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 6)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 24)
        .frame(width: 240)
        .frame(maxHeight: .infinity)
        .background(Theme.surface)
    }

    private func tabButton(_ tab: HomeModel.Tab) -> some View {
        let selected = model.tab == tab
        return Button {
            model.tab = tab
        } label: {
            HStack(spacing: 10) {
                // L'icône rebondit et se remplit de citron quand on choisit l'onglet.
                AnimationView(animation: tab.icon, playback: .toggle(on: selected))
                    .frame(width: 22, height: 22)
                Text(tab.title)
            }
                .font(AppFont.font(14, selected ? .semibold : .medium))
                .foregroundStyle(selected ? Theme.ink : Theme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 12).fill(selected ? Color.white : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
