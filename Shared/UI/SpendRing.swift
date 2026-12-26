import SwiftUI

/// Circular spend-vs-goal ring with soft glow, animated fill, time-elapsed marker,
/// and optional cute mascot badge positioned cleanly at the top-right.
struct SpendRing: View {
    var progress: Double
    var timeProgress: Double?
    var status: BudgetStatus
    var lineWidth: CGFloat = 14
    var showMascot: Bool = false
    var animateMascot: Bool = false

    @State private var appeared = false

    private var shownProgress: Double {
        appeared ? min(progress, 1) : 0
    }

    private var overflowProgress: Double {
        appeared ? min(max(progress - 1, 0), 1) : 0
    }

    var body: some View {
        ZStack {
            // Soft background track
            Circle()
                .stroke(status.color.opacity(0.14), lineWidth: lineWidth)

            // Main animated progress arc
            Circle()
                .trim(from: 0, to: shownProgress)
                .stroke(
                    AngularGradient(
                        colors: [status.color.opacity(0.65), status.color],
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360 * max(shownProgress, 0.01))),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: status.color.opacity(0.32), radius: lineWidth * 0.35)

            // Cute inner overflow lap when over budget
            if overflowProgress > 0 {
                Circle()
                    .trim(from: 0, to: overflowProgress)
                    .stroke(
                        DS.Palette.over,
                        style: StrokeStyle(lineWidth: lineWidth * 0.42, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }

            // "Time elapsed in month" notch marker
            if let timeProgress, status != .noGoal {
                Capsule()
                    .fill(Color.primary.opacity(0.75))
                    .frame(width: 2.5, height: lineWidth + 4)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .rotationEffect(.degrees(360 * min(timeProgress, 1)))
                    .padding(-2)
            }

            // Optional floating mascot chip
            if showMascot {
                DSWidgetMascot(status: status, size: max(lineWidth * 1.65, 22), animateTrigger: animateMascot)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .offset(x: lineWidth * 0.15, y: -lineWidth * 0.1)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(lineWidth / 2)
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.72)) {
                appeared = true
            }
        }
        .onChange(of: progress) { _, _ in
            withAnimation(.spring(response: 0.65, dampingFraction: 0.72)) {
                appeared = true
            }
        }
    }
}
