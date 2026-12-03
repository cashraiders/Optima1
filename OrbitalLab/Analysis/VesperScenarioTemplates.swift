import SwiftUI

struct VesperScenarioTemplateChoices: View {
    let workspace: VesperWorkspace

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LumenSectionHeading(title: "Example scenarios")
            ForEach(ZenithExercise.allCases) { exercise in
                templateRow(exercise)
            }
        }
    }

    private func templateRow(_ exercise: ZenithExercise) -> some View {
        Button { open(exercise) } label: {
            HStack(alignment: .top, spacing: 10) {
                LumenTileIcon(icon: exercise.icon, color: accent(for: exercise), size: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text(exercise.rawValue)
                        .font(LumenType.label())
                        .foregroundStyle(LumenColor.primary)
                    Text(exercise.summary)
                        .font(LumenType.body(13))
                        .foregroundStyle(LumenColor.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 3)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent(for: exercise))
                    .padding(.top, 5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .lumenPanel(radius: 14)
        }
        .buttonStyle(LumenPress())
        .accessibilityHint("Opens this scenario on the globe")
    }

    private func accent(for exercise: ZenithExercise) -> Color {
        switch exercise {
        case .debris: LumenColor.amber
        case .coverage: LumenColor.cyan
        case .ellipse: LumenColor.lavender
        case .navigation: LumenColor.mint
        }
    }

    private func open(_ exercise: ZenithExercise) {
        let scenario = workspace.scenarios.first { $0.id == exampleID(for: exercise) } ?? create(exercise)
        workspace.openScenario(scenario)
    }

    private func create(_ exercise: ZenithExercise) -> VesperScenario {
        let generated = exercise.scenario(at: workspace.referenceDate)
        let scenario = VesperScenario(id: exampleID(for: exercise), name: exercise.rawValue,
                                      objects: generated.objects, date: generated.date, notes: generated.notes)
        workspace.saveScenario(scenario)
        return scenario
    }

    private func exampleID(for exercise: ZenithExercise) -> String { "example-\(exercise.rawValue)" }
}
