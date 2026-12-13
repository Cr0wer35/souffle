import AppKit
import SwiftUI

struct OnboardingSidebar: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            HStack(spacing: 10) {
                Image(nsImage: LogoImage.appIcon(size: 64)).resizable().frame(width: 34, height: 34)
                Text("souffle").headline(21)
            }
            .padding(.top, 40)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(OnboardingModel.Step.allCases, id: \.self) { step in
                    StepRow(step: step, title: step.title(offersAccount: model.offersAccount),
                            subtitle: step.subtitle(dictationKey: model.dictationKey, offersAccount: model.offersAccount),
                            isCurrent: model.step == step, isDone: model.isDone(step)) {
                        model.step = step
                    }
                }
            }
            Spacer()
            Text("Pour dicter, Souffle n’a besoin que de deux autorisations\u{00A0}: le micro et l’Accessibilité.")
                .font(AppFont.font(12))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            MadeInFranceBadge()
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 24)
        .frame(width: 250)
        .frame(maxHeight: .infinity)
        .background(Color.white)
    }
}

struct StepRow: View {
    let step: OnboardingModel.Step
    let title: String
    let subtitle: String
    let isCurrent: Bool
    let isDone: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(isDone ? Theme.lime400 : (isCurrent ? Theme.ink : Theme.border))
                    if isDone {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Theme.lime950)
                            .transition(.scale.combined(with: .opacity))
                    } else {
                        Text("\(step.rawValue + 1)").font(AppFont.font(12, .bold))
                            .foregroundStyle(isCurrent ? Color.white : Theme.secondaryText)
                    }
                }
                .frame(width: 26, height: 26)
                .animation(.spring(duration: 0.4, bounce: 0.4), value: isDone)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(AppFont.font(14, .semibold)).foregroundStyle(Theme.ink)
                    Text(subtitle).font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12).fill(isCurrent ? Theme.surface : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
