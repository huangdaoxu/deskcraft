import SwiftUI

struct SettingsView: View {
    @ObservedObject var engine: ScrollEngine
    @ObservedObject var launchManager: LaunchAgentManager

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            statusCard
            scrollControlsSection
            generalSection
            liveTestFooter
            transparencyFooter
        }
        .padding(20)
        .frame(width: 400)
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle)
                        .font(.headline)
                    Text(statusSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("", isOn: $engine.isEnabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }

            if engine.isEnabled && !engine.isTapActive {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("请在「系统与App保护覆盖」（macOS 27.3 以前叫「辅助功能」）里点「+」添加 MouseScroll，再选「覆盖系统保护」。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Button("打开系统设置授权") {
                            engine.openAccessibilitySettings()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button("刷新状态") {
                            engine.refreshStatusAndSync()
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var scrollControlsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("鼠标滚轮方向（不影响触控板）")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 0) {
                Toggle(isOn: $engine.reverseVertical) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("反转垂直滚动（上下）")
                        Text("保持系统「自然滚动」开启，仅反转外接鼠标滚轮")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                Divider().padding(.leading, 12)

                Toggle(isOn: $engine.reverseHorizontal) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("反转水平滚动（左右）")
                        Text("适用于支持滚轮左右倾斜或侧滚轮的鼠标（如罗技 MX / M 系列）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .disabled(!engine.isEnabled)
            .opacity(engine.isEnabled ? 1 : 0.6)
        }
    }

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("常规")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 0) {
                Toggle(isOn: Binding(
                    get: { launchManager.isEnabled },
                    set: { launchManager.setEnabled($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("登录时自动启动")
                        if let error = launchManager.lastError {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.red)
                        } else {
                            Text("写入 ~/Library/LaunchAgents，启动后静默驻留")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                Divider().padding(.leading, 12)

                Toggle("在顶部菜单栏显示图标", isOn: $engine.showMenuBarIcon)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
    }

    private var liveTestFooter: some View {
        HStack(spacing: 8) {
            Image(systemName: monitorIcon)
                .foregroundStyle(monitorColor)
            Text(monitorText)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var transparencyFooter: some View {
        HStack {
            Text("开源 · 不联网 · 只看得到滚轮事件")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Spacer()
            Button("退出") {
                NSApp.terminate(nil)
            }
            .buttonStyle(.link)
            .font(.caption)
        }
    }

    private var statusColor: Color {
        if !engine.isEnabled { return .secondary }
        return engine.isTapActive ? .green : .orange
    }

    private var statusTitle: String {
        if !engine.isEnabled { return String(localized: "已暂停") }
        return engine.isTapActive ? String(localized: "运行中") : String(localized: "等待系统授权")
    }

    private var statusSubtitle: String {
        if !engine.isEnabled { return String(localized: "鼠标与触控板均使用系统默认方向") }
        return engine.isTapActive
            ? String(localized: "外接鼠标滚轮已独立反转，触控板不受影响")
            : String(localized: "授权完成后会自动激活，无需重启")
    }

    private var monitorIcon: String {
        switch engine.lastScroll {
        case .none: return "computermouse"
        case .mouseReversed: return "arrow.up.arrow.down.circle.fill"
        case .mousePassedThrough: return "computermouse.fill"
        case .trackpadPassedThrough: return "hand.point.up.left.fill"
        }
    }

    private var monitorColor: Color {
        switch engine.lastScroll {
        case .none: return .secondary
        case .mouseReversed: return .green
        case .mousePassedThrough: return .secondary
        case .trackpadPassedThrough: return .blue
        }
    }

    private var monitorText: String {
        switch engine.lastScroll {
        case .none:
            return String(localized: "滚一下鼠标或滑一下触控板，这里会显示实时识别结果")
        case .mouseReversed:
            return String(localized: "最近检测：外接鼠标滚轮（已自动反转）")
        case .mousePassedThrough:
            return String(localized: "最近检测：外接鼠标滚轮（当前方向未开启反转）")
        case .trackpadPassedThrough:
            return String(localized: "最近检测：MacBook 触控板（原样放行，未做任何修改）")
        }
    }
}
