import SwiftUI

struct GaugeView: View {
    let title: String
    let value: String
    let sub: String
    let fraction: Double
    let percentText: String
    let gradientColors: [Color]

    private var clampedFraction: Double {
        min(max(fraction, 0), 1)
    }

    var body: some View {
        HStack(spacing: 12) {
            ring
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.muted)
                Text(value)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.ink)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(sub)
                    .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                    .foregroundColor(Theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.card.opacity(0.72))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.line.opacity(0.5), lineWidth: 0.5)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value), \(percentText), \(sub)")
    }

    private var ring: some View {
        ZStack {
            Circle()
                .stroke(Theme.line.opacity(0.85), lineWidth: 4.5)
            Circle()
                .trim(from: 0, to: max(0.001, clampedFraction))
                .stroke(
                    LinearGradient(colors: gradientColors,
                                   startPoint: .topLeading,
                                   endPoint: .bottomTrailing),
                    style: StrokeStyle(lineWidth: 4.5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            Text(percentText)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(Theme.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 4)
        }
        .frame(width: 48, height: 48)
        .animation(.easeOut(duration: 0.5), value: clampedFraction)
        .accessibilityHidden(true)
    }
}
