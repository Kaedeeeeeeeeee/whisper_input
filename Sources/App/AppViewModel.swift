import AppKit
import Foundation
import Combine
import Carbon
import Audio
import Hotkey
import Shared
import WhisperBridge

@MainActor
final class AppViewModel: ObservableObject {
    @Published private(set) var availableModels: [URL] = []
    @Published var selectedModelPath: String? {
        didSet {
            guard selectedModelPath != oldValue else { return }
            if let path = selectedModelPath {
                modelURL = URL(fileURLWithPath: path)
            } else {
                modelURL = nil
            }
        }
    }
    @Published var modelURL: URL? {
        didSet {
            guard oldValue != modelURL else { return }
            setupSessionIfNeeded()
        }
    }
    @Published var selectedTask: TranscriptionTask = .transcribe {
        didSet { setupSessionIfNeeded() }
    }
    @Published var useGPU: Bool = true {
        didSet { setupSessionIfNeeded() }
    }
    @Published var statusMessage: String = ""

    let controller = TranscriptionController()

    private let hotkeyManager = GlobalHotkeyManager()
    private let defaultModelDirectory: URL
    private let projectRoot: URL
    private var cancellables = Set<AnyCancellable>()

    init() {
        let fileURL = URL(fileURLWithPath: #filePath)
        projectRoot = fileURL
            .deletingLastPathComponent() // AppViewModel.swift
            .deletingLastPathComponent() // App
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // WhisperTranscriber
            .deletingLastPathComponent() // macos

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        defaultModelDirectory = appSupport.appendingPathComponent("WhisperTranscriber/Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: defaultModelDirectory, withIntermediateDirectories: true)
        statusMessage = "未检测到模型，请先下载"

        registerHotkey()
        bindController()
        refreshAvailableModels()
    }

    func registerHotkey() {
        let hotkey = GlobalHotkeyManager.Hotkey(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(cmdKey))
        hotkeyManager.register(hotkey) { [weak self] in
            Task { @MainActor in
                self?.toggleRecording()
            }
        }
    }

    func toggleRecording() {
        switch controller.state {
        case .idle:
            controller.startRecording()
            statusMessage = "录音中..."
        case .recording:
            controller.stopRecordingAndTranscribe()
            statusMessage = "转写中..."
        case .transcribing:
            statusMessage = "正在处理，请稍等"
        case .error(let message):
            statusMessage = message
        }
    }

    func refreshAvailableModels() {
        let fileManager = FileManager.default
        let contents = (try? fileManager.contentsOfDirectory(at: defaultModelDirectory,
                                                             includingPropertiesForKeys: [.isRegularFileKey],
                                                             options: [.skipsHiddenFiles])) ?? []
        availableModels = contents.filter { url in
            let ext = url.pathExtension.lowercased()
            return ext == "bin" || ext == "gguf"
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }

        if let current = modelURL, !availableModels.contains(current) {
            modelURL = nil
        }

        if modelURL == nil, let first = availableModels.first {
            selectedModelPath = first.path
        }

        if availableModels.isEmpty {
            statusMessage = "未检测到模型，请先下载"
        }
    }

    func downloadModel(preset: WhisperModelPreset) {
        statusMessage = "正在下载模型：\(preset.displayName)"
        Task.detached(priority: .background) { [weak self] in
            guard let self else { return }
            let scriptURL = self.projectRoot.appendingPathComponent("third_party/whisper.cpp/models/download-ggml-model.sh")

            guard FileManager.default.fileExists(atPath: scriptURL.path) else {
                await MainActor.run {
                    self.statusMessage = "未找到下载脚本，请确保已初始化 whisper.cpp 子模块"
                }
                return
            }

            do {
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
            } catch {
                // ignore permission failures
            }

            let process = Process()
            process.executableURL = scriptURL
            process.currentDirectoryURL = scriptURL.deletingLastPathComponent()
            process.arguments = [preset.rawValue, self.defaultModelDirectory.path]

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                await MainActor.run {
                    self.statusMessage = "下载启动失败：\(error.localizedDescription)"
                }
                return
            }

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8) ?? ""

            await MainActor.run {
                if process.terminationStatus == 0 {
                    self.statusMessage = "模型下载完成：\(preset.displayName)"
                    self.refreshAvailableModels()
                } else {
                    self.statusMessage = "模型下载失败，详情见控制台"
                    NSLog("Whisper model download failed: %@", output)
                }
            }
        }
    }

    func openModelDirectory() {
        NSWorkspace.shared.open(defaultModelDirectory)
    }

    private func bindController() {
        controller.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                switch state {
                case .idle:
                    if self?.modelURL == nil {
                        self?.statusMessage = "未检测到模型，请先下载"
                    } else if self?.controller.isSessionReady == true {
                        self?.statusMessage = "模型已加载，按 ⌘T 开始录音"
                    } else {
                        self?.statusMessage = "正在加载模型..."
                    }
                case .recording:
                    self?.statusMessage = "录音中..."
                case .transcribing:
                    self?.statusMessage = "转写中..."
                case .error(let message):
                    self?.statusMessage = message
                }
            }
            .store(in: &cancellables)

        controller.$lastResult
            .compactMap { $0 }
            .receive(on: RunLoop.main)
            .sink { result in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(result.text, forType: .string)
                let textObject = result.text as NSString
                NSApp.sendAction(#selector(NSText.insertText(_:)), to: nil, from: textObject)
            }
            .store(in: &cancellables)
    }

    private func setupSessionIfNeeded() {
        guard let modelURL else {
            statusMessage = availableModels.isEmpty ? "未检测到模型，请先下载" : "请选择 Whisper 模型"
            return
        }
        statusMessage = "正在加载模型..."
        let config = TranscriptionConfig(
            modelPath: modelURL,
            task: selectedTask,
            language: nil,
            shouldUseGPU: useGPU
        )
        controller.configure(modelPath: modelURL, config: config)
        statusMessage = "模型已加载"
    }
}

extension AppViewModel {
    enum WhisperModelPreset: String, CaseIterable, Identifiable {
        case tiny
        case base
        case small
        case medium
        case largeV3 = "large-v3"
        case turbo = "large-v3-turbo"

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .tiny: return "tiny (≈39M)"
            case .base: return "base (≈74M)"
            case .small: return "small (≈244M)"
            case .medium: return "medium (≈769M)"
            case .largeV3: return "large-v3 (≈1550M)"
            case .turbo: return "large-v3-turbo"
            }
        }
    }
}
