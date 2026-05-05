import SwiftUI

struct RobotOwlLogoView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.02, green: 0.08, blue: 0.10),
                            Color(red: 0.02, green: 0.35, blue: 0.36),
                            Color(red: 0.12, green: 0.64, blue: 0.62)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            OwlBody()
                .fill(Color(red: 0.74, green: 0.84, blue: 0.87))
                .padding(5)

            OwlBody()
                .fill(Color(red: 0.10, green: 0.15, blue: 0.18))
                .padding(8)

            HStack(spacing: 2) {
                EyeView()
                EyeView()
            }
            .padding(.bottom, 4)

            Diamond()
                .fill(Color(red: 1.0, green: 0.68, blue: 0.20))
                .frame(width: 9, height: 9)
                .offset(y: 7)

            RoundedRectangle(cornerRadius: 4)
                .fill(Color(red: 0.78, green: 0.88, blue: 0.90))
                .frame(width: 20, height: 12)
                .offset(y: 19)

            VStack(spacing: 2) {
                Capsule()
                    .fill(Color(red: 0.06, green: 0.16, blue: 0.18))
                Capsule()
                    .fill(Color(red: 0.06, green: 0.16, blue: 0.18))
            }
            .frame(width: 13, height: 7)
            .offset(y: 19)
        }
        .frame(width: 44, height: 44)
        .accessibilityLabel("Robot owl logo")
    }
}

private struct EyeView: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Color(red: 0.88, green: 0.96, blue: 0.96))
            Circle()
                .fill(Color(red: 0.02, green: 0.06, blue: 0.08))
                .padding(4)
            Circle()
                .fill(Color(red: 0.26, green: 0.98, blue: 0.91))
                .padding(7)
            Circle()
                .fill(.white)
                .frame(width: 4, height: 4)
                .offset(x: 2, y: -2)
        }
        .frame(width: 17, height: 17)
    }
}

private struct OwlBody: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.22, y: rect.maxY * 0.72))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.18, y: rect.maxY * 0.34))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.12))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.32, y: rect.minY + rect.height * 0.20))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.12))
        path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.32, y: rect.minY + rect.height * 0.20))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.12))
        path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.18, y: rect.maxY * 0.34))
        path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.22, y: rect.maxY * 0.72))
        path.closeSubpath()
        return path
    }
}

private struct Diamond: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        path.closeSubpath()
        return path
    }
}
