import AppKit
import MicHopCore
import SwiftUI

private enum StatusTone {
    case ok, active, warn, bad, idle

    var color: Color {
        switch self {
        case .ok: return .green
        case .active: return .blue
        case .warn: return .orange
        case .bad: return .red
        case .idle: return .secondary
        }
    }
}

/// Static status indicator dot (no infinite animation, keeping WindowServer idle CPU near 0%).
private struct StatusDot: View {
    let tone: StatusTone
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(tone.color.gradient)
            .frame(width: size, height: size)
            .shadow(color: tone == .idle ? .clear : tone.color.opacity(0.55), radius: 3)
            .accessibilityHidden(true)
    }
}

struct PopoverView: View {
    @Bindable var controller: BridgeController
    @State private var showSettings = false
    @State private var draftConfig = BridgeConfig()
    @State private var portText = "48200"
    @State private var copiedSecret = false
    @State private var copiedBrew = false

    private var heroTone: StatusTone {
        switch controller.role {
        case .sender:
            return controller.peerConnected ? .ok : .active
        case .receiver:
            return .ok
        case .standby:
            return .idle
        case .paused:
            return .warn
        case .missingVirtualDevice:
            return .bad
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection
            updateBannerIfNeeded
            if controller.micPermissionStatus == .denied || controller.micPermissionStatus == .restricted {
                permissionBanner
            }
            statusCard
            if let warning = controller.peerVersionWarning {
                errorBanner(warning)
            }
            if let error = controller.lastError {
                errorBanner(error)
            }
            settingsToggleRow
            if showSettings {
                settingsPanel
            }
            Divider()
            footerBar
        }
        .padding(14)
        .frame(width: 344)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            draftConfig = controller.config
            portText = String(controller.config.port)
            if controller.config.trimmedPeerHost.isEmpty {
                showSettings = true
            }
            controller.setPopoverVisible(true)
        }
        .onDisappear {
            controller.setPopoverVisible(false)
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 12) {
            Image(systemName: controller.menuBarSymbol)
                .font(.system(size: 18, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(heroTone.color)
                .frame(width: 36, height: 36)
                .background(heroTone.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("MicHop")
                        .font(.headline)
                    HStack(spacing: 4) {
                        StatusDot(tone: heroTone, size: 7)
                        Text(controller.roleTitle)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(heroTone.color)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(heroTone.color.opacity(0.12), in: Capsule())
                }
                Text(controller.statusSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                controller.toggleEnabled()
            } label: {
                Image(systemName: controller.config.enabled ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.bordered)
            .help(controller.config.enabled ? "暫停橋接" : "恢復橋接")
        }
    }

    // MARK: - Status Card

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            statusRow(
                icon: "mic.fill",
                label: "實體麥克風",
                value: controller.sourceMic?.name ?? "未插入",
                tone: controller.sourceMic != nil ? .ok : .idle
            )

            HStack(spacing: 8) {
                statusRow(
                    icon: "waveform.path",
                    label: "虛擬通道",
                    value: controller.virtualOutput?.name ?? "未安裝",
                    tone: controller.virtualOutput != nil ? .ok : .bad
                )
                if controller.virtualOutput == nil {
                    Button(copiedBrew ? "已複製" : "安裝指令") {
                        controller.copyBlackHoleInstallCommand()
                        copiedBrew = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedBrew = false }
                    }
                    .controlSize(.mini)
                    .buttonStyle(.bordered)
                }
            }

            statusRow(
                icon: "network",
                label: "對端連線",
                value: peerStatusText,
                tone: peerTone
            )

            Divider()

            levelMeterRow

            gainSliderRow
        }
        .padding(11)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var peerTone: StatusTone {
        if controller.config.trimmedPeerHost.isEmpty { return .warn }
        return controller.peerConnected ? .ok : .idle
    }

    private var peerStatusText: String {
        let host = controller.config.trimmedPeerHost
        guard !host.isEmpty else { return "尚未設定" }
        if controller.peerConnected {
            let pps = controller.role == .sender ? controller.txPacketsPerSec : controller.rxPacketsPerSec
            return pps > 0 ? "\(host) · \(pps) pkt/s" : "\(host) · 已連線"
        }
        return "\(host) · 等待中"
    }

    private func statusRow(icon: String, label: String, value: String, tone: StatusTone) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 14)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            HStack(spacing: 5) {
                StatusDot(tone: tone, size: 6)
                Text(value)
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private var levelMeterRow: some View {
        let normalized = Double(max(0, min(1, (controller.levelDB + 60.0) / 60.0)))
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("收音電平")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.0f dB", controller.levelDB))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(levelBarGradient)
                        .frame(width: max(4, geo.size.width * normalized))
                }
            }
            .frame(height: 6)
        }
    }

    private var levelBarGradient: LinearGradient {
        LinearGradient(
            colors: [.green, .yellow, .orange],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private var gainSliderRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("收音增益")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if controller.role == .receiver {
                    Text("（請在發送端調整）")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Text(controller.config.gainDB > 0 ? String(format: "+%.0f dB", controller.config.gainDB) : "0 dB")
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(controller.config.gainDB > 0 ? .primary : .secondary)
            }
            Slider(
                value: Binding(
                    get: { controller.config.gainDB },
                    set: { controller.setGainDB($0) }
                ),
                in: 0...BridgeConfig.maxGainDB,
                step: 1
            )
            .controlSize(.small)
        }
    }

    // MARK: - Banners

    @ViewBuilder
    private var updateBannerIfNeeded: some View {
        switch controller.updateStatus {
        case .available(let candidate):
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(.blue)
                Text("有新版本 \(candidate.tagName)")
                    .font(.caption.weight(.medium))
                Spacer()
                Button("一鍵更新") {
                    controller.installAvailableUpdate()
                }
                .controlSize(.mini)
                .buttonStyle(.borderedProminent)
            }
            .padding(9)
            .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        case .installing:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("正在下載並驗證更新，完成後自動重啟…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        case .failed(let message):
            errorBanner("更新檢查失敗：\(message)")
        default:
            EmptyView()
        }
    }

    private var permissionBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(.orange)
            Text("尚未授權麥克風權限")
                .font(.caption)
            Spacer()
            Button("前往設定") {
                controller.openMicrophonePrivacySettings()
            }
            .controlSize(.mini)
            .buttonStyle(.borderedProminent)
        }
        .padding(9)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.red)
            Text(message)
                .font(.caption2)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - Settings

    private var settingsToggleRow: some View {
        Button {
            showSettings.toggle()
        } label: {
            HStack {
                Label("連線與裝置設定", systemImage: "slider.horizontal.3")
                    .font(.callout.weight(.medium))
                Spacer()
                Image(systemName: showSettings ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var settingsPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    labeledField("對端 IP / Host", placeholder: "例：100.64.0.2", text: $draftConfig.peerHost)
                    labeledField("Port", placeholder: "48200", text: $portText)
                        .frame(width: 72)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("共用金鑰（兩台需一致）")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(copiedSecret ? "已複製" : "複製") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(draftConfig.sharedSecret, forType: .string)
                            copiedSecret = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copiedSecret = false }
                        }
                        .controlSize(.mini)
                        .buttonStyle(.borderless)
                        Button("重產") {
                            draftConfig.sharedSecret = BridgeConfig.generateSecret()
                        }
                        .controlSize(.mini)
                        .buttonStyle(.borderless)
                    }
                    TextField("shared-secret", text: $draftConfig.sharedSecret)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospaced())
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("來源麥克風關鍵字")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        let candidates = controller.availableInputNames.filter {
                            !$0.localizedCaseInsensitiveContains(draftConfig.virtualDeviceKeyword)
                        }
                        if !candidates.isEmpty {
                            Menu("偵測到的麥克風") {
                                ForEach(candidates, id: \.self) { name in
                                    Button(name) {
                                        draftConfig.micNameKeyword = name
                                    }
                                }
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                            .font(.caption2)
                        }
                    }
                    TextField("USB Microphone", text: $draftConfig.micNameKeyword)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospaced())
                }

                labeledField("虛擬通道關鍵字", placeholder: "BlackHole 2ch", text: $draftConfig.virtualDeviceKeyword)

                Toggle("發送時同步寫入本機 BlackHole", isOn: $draftConfig.feedLocalVirtualDevice)
                    .font(.caption)

                Toggle("僅在有 App 收音時輸出到 BlackHole", isOn: $draftConfig.onDemandVirtualOutput)
                    .font(.caption)
                    .help("平時自動靜音，防止遠端桌面或錄影工具傳出自己的聲音；按下語音輸入快捷鍵時自動開啟。")

                Toggle("登入時自動啟動", isOn: Binding(
                    get: { controller.launchAtLogin },
                    set: { _ in controller.toggleLaunchAtLogin() }
                ))
                .font(.caption)

                HStack {
                    Spacer()
                    Button("套用並儲存") {
                        if let parsed = UInt16(portText.trimmingCharacters(in: .whitespacesAndNewlines)), parsed > 0 {
                            draftConfig.port = parsed
                        }
                        draftConfig.gainDB = controller.config.gainDB
                        controller.saveAndApply(draftConfig)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.top, 2)
            }
            .padding(10)
        }
        .frame(maxHeight: 290)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func labeledField(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.caption.monospaced())
        }
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 10) {
            Button {
                controller.rescanNow()
            } label: {
                Label("重新掃描", systemImage: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.borderless)

            Button {
                controller.checkForUpdates(silent: false)
            } label: {
                switch controller.updateStatus {
                case .checking:
                    Text("檢查中…").font(.caption)
                case .upToDate:
                    Text("已是最新").font(.caption).foregroundStyle(.green)
                default:
                    Text("檢查更新").font(.caption)
                }
            }
            .buttonStyle(.borderless)
            .disabled(controller.updateStatus == .checking || controller.updateStatus == .installing)

            Spacer()

            Text("v\(controller.appVersion)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)

            Button("結束") {
                controller.quit()
            }
            .font(.caption)
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
    }
}
