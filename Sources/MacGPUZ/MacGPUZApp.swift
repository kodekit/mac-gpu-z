import GPUCore
import SwiftUI

struct MacGPUZApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("MacGPU-Z", id: "main") {
            MainWindow(model: model)
                .containerBackground(.thinMaterial, for: .window)
                .task { await captureIfRequested() }
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .saveItem) {
                Button("Save Screenshot…", action: model.saveScreenshot).keyboardShortcut("s", modifiers: [.command, .shift])
                Button("Copy Report", action: model.copyReport).keyboardShortcut("c", modifiers: [.command, .shift])
                Button("Detect Hardware Again", action: model.rescan).keyboardShortcut("r")
            }
        }
    }

    private func captureIfRequested() async {
        guard let path = model.options.capturePath else { return }
        try? await Task.sleep(for: .seconds(2))
        do { try (WindowCapture.png() ?? Data()).write(to: URL(fileURLWithPath: path)) } catch { print(error) }
        NSApp.terminate(nil)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct MainWindow: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 10) {
            Picker("Section", selection: $model.tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.large)

            if model.isSample {
                Label("Sample data. This is not a card in this Mac.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout.weight(.medium)).foregroundStyle(.orange)
            }

            Group {
                if model.gpu == nil {
                    ContentUnavailableView("No graphics card found", systemImage: "cpu",
                                           description: Text("macOS did not list a display device on the PCI bus."))
                } else {
                    switch model.tab {
                    case .card: CardTab(model: model)
                    case .sensors: SensorsTab(model: model)
                    case .advanced: AdvancedTab(model: model)
                    case .validation: ValidationTab(model: model)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            HStack {
                if model.snapshot.gpus.count > 1 {
                    Picker("Graphics card", selection: $model.selectedID) {
                        ForEach(model.snapshot.gpus) { gpu in
                            Text(SpecSheetBuilder.build(gpu, system: model.snapshot.system)[.name].value ?? "Unknown card").tag(Optional(gpu.id))
                        }
                    }
                    .labelsHidden().fixedSize()
                }
                Spacer()
                Button("Close") { NSApp.keyWindow?.performClose(nil) }.keyboardShortcut(.cancelAction)
            }
        }
        .padding([.horizontal, .bottom], 16).padding(.top, 6)
        .frame(width: 620, height: 660)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbar {
            ToolbarItemGroup {
                Button("Screenshot", systemImage: "camera", action: model.saveScreenshot).help("Save a picture of this window")
                Menu("More", systemImage: "ellipsis") {
                    ForEach(Report.Format.allCases) { format in Button("Export \(format.rawValue)…") { model.exportReport(format) } }
                    Divider()
                    Button("Copy Report", action: model.copyReport)
                    Button("Detect Hardware Again", action: model.rescan)
                }
                .menuIndicator(.hidden)
            }
        }
        .alert("Something went wrong", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") {}
        } message: { Text(model.errorMessage ?? "") }
    }
}
