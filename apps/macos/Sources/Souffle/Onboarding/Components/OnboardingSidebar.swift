import AppKit
import SouffleCore
import SwiftUI

struct OnboardingSidebar: View {
    static let width: CGFloat = 250

    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 10) {
                Image(nsImage: LogoImage.appIcon(size: 64)).resizable().frame(width: 34, height: 34)
                Text("souffle").headline(21)
            }
            .padding(.top, 40)

            ForEach(OnboardingStep.Chapter.allCases, id: \.self) { chapter in
                VStack(alignment: .leading, spacing: 2) {
                    if let title = chapter.title {
                        Text(title).font(AppFont.font(12, .semibold)).foregroundStyle(Theme.secondaryText)
                            .padding(.leading, 10).padding(.bottom, 2)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(chapter.steps, id: \.self) { step in
                        StepRow(step: step, title: step.title, subtitle: step.subtitle,
                                isCurrent: model.step == step, isDone: model.isDone(step)) {
                            model.open(step)
                        }
                        .disabled(step.rawValue > model.reached.rawValue)
                    }
                }
            }
            Spacer()
            MadeInFranceBadge()
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 24)
        .frame(width: Self.width)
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
                        LineIconView(icon: .check, size: 16, weight: 3).foregroundStyle(Theme.lime950)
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
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).fill(isCurrent ? Theme.surface : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
