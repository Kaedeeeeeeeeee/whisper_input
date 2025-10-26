import SwiftUI
import AppKit

@main
struct WhisperTranscriberApp: App {
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 460, height: 360)

        MenuBarExtra("WhisperTranscriber", systemImage: "waveform") {
            VStack(spacing: 12) {
                Text(viewModel.statusMessage)
                    .font(.caption)
                Button(action: viewModel.toggleRecording) {
                    Text(viewModel.controller.state == .recording ? "结束录音" : "开始录音")
                }
                modelMenu
                Divider()
                Button("退出") {
                    NSApp.terminate(nil)
                }
            }
            .padding(8)
            .frame(width: 220)
        }
    }

    private var modelMenu: some View {
        Group {
            if viewModel.availableModels.isEmpty {
                Menu("下载模型…") {
                    ForEach(AppViewModel.WhisperModelPreset.allCases) { preset in
                        Button(preset.displayName) {
                            viewModel.downloadModel(preset: preset)
                        }
                    }
                }
            } else {
                Menu("模型选项") {
                    Section("当前模型") {
                        ForEach(viewModel.availableModels, id: \.path) { url in
                            Button(url.lastPathComponent) {
                                viewModel.selectedModelPath = url.path
                            }
                        }
                    }
                    Section("下载") {
                        ForEach(AppViewModel.WhisperModelPreset.allCases) { preset in
                            Button(preset.displayName) {
                                viewModel.downloadModel(preset: preset)
                            }
                        }
                    }
                    Button("打开模型文件夹") {
                        viewModel.openModelDirectory()
                    }
                    Button("刷新列表") {
                        viewModel.refreshAvailableModels()
                    }
                }
            }
        }
    }
}
