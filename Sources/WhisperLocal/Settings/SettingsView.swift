import SwiftUI

struct SettingsView: View {
    @AppStorage(Preferences.leadKey) private var lead = Preferences.defaultLead
    @AppStorage(Preferences.pauseKey) private var pause = Preferences.defaultPause
    @AppStorage(Preferences.previewKey) private var livePreview = true
    @AppStorage(Preferences.summaryKey) private var summarize = false
    @State private var hotkey: HotKeyBinding = Preferences.hotkey
    @State private var llmEnabled: Bool = Preferences.llmEnabled
    @State private var language: String = Preferences.language ?? ""
    @State private var recordingMode: RecordingMode = Preferences.recordingMode
    @State private var launchAtLogin: Bool = LoginItem.isEnabled
    @State private var loginStatus = LoginItem.statusDescription
    @ObservedObject var modelStatus: ModelStatus = AppDelegate.modelStatus

    var onHotkeyChange: (HotKeyBinding) -> Void
    var onLLMChange: (Bool) -> Void
    var onInputDeviceChange: (String?) -> Void
    var onRecordingModeChange: (RecordingMode) -> Void

    var body: some View {
        Form {
            Section("Whisper model") {
                HStack(spacing: 10) {
                    statusIcon
                    VStack(alignment: .leading, spacing: 2) {
                        Text(modelStatus.modelName.isEmpty ? "—" : modelStatus.modelName)
                            .font(.system(.body, design: .monospaced))
                        Text(modelStatus.statusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if case .downloading(let p) = modelStatus.phase {
                        ProgressView(value: p)
                            .progressViewStyle(.linear)
                            .frame(width: 120)
                    }
                }
            }
            Section("Microphone") {
                AudioDevicePicker(initial: Preferences.inputDeviceUID) { uid in
                    Preferences.inputDeviceUID = uid
                    onInputDeviceChange(uid)
                }
            }
            Section("Language") {
                Picker("", selection: $language) {
                    Text("Auto-detect").tag("")
                    Text("German (Deutsch)").tag("de")
                    Text("English").tag("en")
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
            Section("Hotkey") {
                HotKeyCaptureView(binding: $hotkey)
                    .frame(height: 36)
                Button("Reset to default") {
                    hotkey = .default
                }
                if hotkey.isDoubleControl {
                    Text("Tap Control twice to start or stop.")
                } else {
                    Picker("Mode", selection: $recordingMode) {
                        ForEach(RecordingMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
            Section("Recording") {
                Toggle("Show live text preview", isOn: $livePreview)
                if hotkey.isDoubleControl || recordingMode == .toggle {
                    Picker("Wait for first words", selection: $lead) {
                        ForEach([10, 20, 30], id: \.self) { Text("\($0) seconds").tag($0) }
                        Text("Until recording limit").tag(0)
                    }
                    Picker("Stop after a pause", selection: $pause) {
                        ForEach([2, 4, 6, 10, 15], id: \.self) { Text("\($0) seconds").tag($0) }
                        Text("Only stop manually").tag(0)
                    }
                }
                Text("Recordings end after \(RecordingActivity.limitMinutes) minutes at the latest.").font(.caption)
            }
            Section("After recording") {
                Toggle("Use on-device Apple Intelligence", isOn: $llmEnabled)
                if llmEnabled {
                    Picker("Output", selection: $summarize) {
                        Text("Clean up full text").tag(false)
                        Text("Summarize").tag(true)
                    }
                    Text("If processing is unavailable, the original transcript is inserted.").font(.caption)
                }
            }
            Section("Startup") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                Text(loginStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Permissions") {
                PermissionsView()
            }
            Section("Logs") {
                LogView()
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .frame(width: 540, height: 720)
        .onChange(of: hotkey) { _, new in
            Preferences.hotkey = new
            onHotkeyChange(new)
        }
        .onChange(of: llmEnabled) { _, new in
            Preferences.llmEnabled = new
            onLLMChange(new)
        }
        .onChange(of: language) { _, new in
            Preferences.language = new.isEmpty ? nil : new
        }
        .onChange(of: recordingMode) { _, new in
            Preferences.recordingMode = new
            onRecordingModeChange(new)
        }
        .onChange(of: launchAtLogin) { _, new in
            LoginItem.setEnabled(new)
            loginStatus = LoginItem.statusDescription
        }
    }

    @ViewBuilder private var statusIcon: some View {
        switch modelStatus.phase {
        case .idle:
            Image(systemName: "circle.dashed").foregroundStyle(.secondary)
        case .downloading:
            Image(systemName: "arrow.down.circle").foregroundStyle(.blue)
        case .loading:
            ProgressView().controlSize(.small)
        case .ready:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .error:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
        }
    }
}
