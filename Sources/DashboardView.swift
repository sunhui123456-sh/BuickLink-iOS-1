import SwiftUI

private enum DashboardTheme: String, CaseIterable, Identifiable {
    case sport = "运动"
    case technology = "科技"
    case classic = "经典"

    var id: String { rawValue }

    var accent: Color {
        switch self {
        case .sport: return Color(red: 1.0, green: 0.32, blue: 0.18)
        case .technology: return Color(red: 0.15, green: 0.72, blue: 1.0)
        case .classic: return Color(red: 0.95, green: 0.72, blue: 0.25)
        }
    }

    var subtitle: String {
        switch self {
        case .sport: return "SPORT"
        case .technology: return "TECH"
        case .classic: return "CLASSIC"
        }
    }
}

struct DashboardView: View {
    @State private var selectedTheme: DashboardTheme = .sport

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("仪表主题预览")
                            .font(.title2.bold())
                        Text("为昂科威 Plus 设计的概念界面")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    clusterPreview
                        .frame(height: 250)

                    HStack(spacing: 10) {
                        ForEach(DashboardTheme.allCases) { theme in
                            Button {
                                selectedTheme = theme
                            } label: {
                                VStack(spacing: 8) {
                                    Circle()
                                        .fill(theme.accent)
                                        .frame(width: 22, height: 22)
                                    Text(theme.rawValue)
                                        .font(.subheadline.weight(.semibold))
                                    if selectedTheme == theme {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(theme.accent)
                                    } else {
                                        Image(systemName: "circle")
                                            .foregroundColor(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color(.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Label("车辆适配", systemImage: "car.side")
                            .font(.headline)
                        Text("车型：2024 款别克昂科威 Plus")
                        Text("已知车机版本：HF3")
                        Text("仪表：全液晶，可切换原厂显示模式")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                    VStack(alignment: .leading, spacing: 8) {
                        Label("当前连接状态：尚未连接原车仪表", systemImage: "info.circle")
                            .font(.headline)
                        Text("现在可以切换的是手机内的主题预览。原车仪表控制接口尚未验证，因此不会向车辆发送未经确认的指令。")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                        Text("下一步：检查原厂仪表模式、车机开放接口及车辆支持的导航显示能力。")
                            .font(.footnote)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Color(.tertiarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .padding()
            }
            .navigationTitle("Buick Dashboard")
        }
    }

    private var clusterPreview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.035, green: 0.055, blue: 0.09), Color.black],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            HStack(spacing: 12) {
                gauge(value: "0", label: "转速 x1000", progress: 0.18)
                VStack(spacing: 12) {
                    Text("BUICK")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .tracking(3)
                        .foregroundColor(selectedTheme.accent)
                    Text(selectedTheme.subtitle)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .tracking(2)
                        .foregroundColor(.white.opacity(0.65))
                    Image(systemName: "car.side.fill")
                        .font(.system(size: 34))
                        .foregroundColor(selectedTheme.accent)
                    Text("P   续航 -- km")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(.white.opacity(0.8))
                }
                .frame(maxWidth: .infinity)
                gauge(value: "0", label: "速度 km/h", progress: 0.04)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 20)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .stroke(selectedTheme.accent.opacity(0.65), lineWidth: 1.5)
        )
    }

    private func gauge(value: String, label: String, progress: CGFloat) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .trim(from: 0.08, to: 0.92)
                    .stroke(Color.white.opacity(0.13), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(90))
                Circle()
                    .trim(from: 0.08, to: 0.08 + 0.84 * progress)
                    .stroke(selectedTheme.accent, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(90))
                VStack(spacing: 2) {
                    Text(value)
                        .font(.system(size: 29, weight: .light, design: .rounded))
                        .foregroundColor(.white)
                    Text(label)
                        .font(.system(size: 8))
                        .foregroundColor(.white.opacity(0.65))
                        .multilineTextAlignment(.center)
                }
            }
            .frame(width: 94, height: 94)
        }
    }
}
