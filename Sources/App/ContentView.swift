import SwiftUI
import Shared

struct ContentView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox(label: Text("模型")) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("模型", selection: selectionBinding) {
                            if viewModel.availableModels.isEmpty {
                                Text("无可用模型").tag("")
                            } else {
                                ForEach(viewModel.availableModels, id: \.path) { url in
                                    Text(url.lastPathComponent).tag(url.path)
                                }
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity)

                        if viewModel.availableModels.isEmpty {
                            Menu("下载模型…") {
                                ForEach(AppViewModel.WhisperModelPreset.allCases) { preset in
                                    Button(preset.displayName) {
                                        viewModel.downloadModel(preset: preset)
                                    }
                                }
                            }
                        } else {
                            Menu("操作") {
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

                    if viewModel.availableModels.isEmpty {
                        Text("首次使用请下载模型").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }

            GroupBox(label: Text("配置")) {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("任务", selection: $viewModel.selectedTask) {
                        ForEach(TranscriptionTask.allCases, id: \.self) { task in
                            Text(task == .transcribe ? "转写" : "翻译").tag(task)
                        }
                    }
                    Toggle("使用 GPU (Metal)", isOn: $viewModel.useGPU)
                }
            }

            HStack {
                Button(action: viewModel.toggleRecording) {
                    Text(buttonTitle)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.modelURL == nil || !viewModel.controller.isSessionReady)
            }

            Text(viewModel.statusMessage)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 420)
    }

    private var selectionBinding: Binding<String> {
        Binding<String>(
            get: { viewModel.selectedModelPath ?? "" },
            set: { newValue in
                viewModel.selectedModelPath = newValue.isEmpty ? nil : newValue
            }
        )
    }

    private var buttonTitle: String {
        switch viewModel.controller.state {
        case .idle:
            return "开始录音"
        case .recording:
            return "结束并转写"
        case .transcribing:
            return "正在转写"
        case .error:
            return "重试"
        }
    }
}
