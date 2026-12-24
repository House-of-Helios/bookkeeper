import SwiftUI
import BookkeeperCore

struct NetworkChoiceRow: View {
    let names: [String]
    let selected: String
    var onPick: (String) -> Void
    var startExpanded: Bool = false

    @State private var expanded = false

    private var shown: [String] {
        expanded ? names : Network.collapsedChoices(from: names, selected: selected)
    }
    private var hiddenCount: Int { names.count - shown.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("ON").font(AppFont.mono(9.5)).tracking(1.2)
                .foregroundStyle(Palette.dim)
            FlowRow(spacing: 6, lineSpacing: 6) {
                ForEach(shown, id: \.self) { name in
                    pill(name, on: selected == name)
                }
                if hiddenCount > 0 {
                    Button { withAnimation(.easeOut(duration: 0.12)) { expanded = true } } label: {
                        Text("+\(hiddenCount) more").font(AppFont.mono(10.5))
                            .fixedSize()
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .foregroundStyle(Palette.dim)
                            .overlay(Capsule().stroke(Palette.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("Show every network this coin is deployed on")
                } else if expanded {
                    Button { withAnimation(.easeOut(duration: 0.12)) { expanded = false } } label: {
                        Text("fewer").font(AppFont.mono(10.5))
                            .fixedSize()
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .foregroundStyle(Palette.dim)
                            .overlay(Capsule().stroke(Palette.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .onAppear { expanded = startExpanded }
    }

    private func pill(_ name: String, on: Bool) -> some View {
        Button { onPick(name) } label: {
            Text(name).font(AppFont.mono(10.5))
                .fixedSize()
                .padding(.horizontal, 9).padding(.vertical, 4)
                .foregroundStyle(on ? Palette.canvas : Palette.dim)
                .background(on ? Palette.ink : Palette.hairline)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
