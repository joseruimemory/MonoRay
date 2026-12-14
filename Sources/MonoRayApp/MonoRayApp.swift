import AppKit
import MonoRayCore
import SwiftUI

@main
struct MonoRayApp: App {
    @NSApplicationDelegateAdaptor(MonoRayDelegate.self) private var delegate
    @State private var vm = MonoRayViewModel()

    var body: some Scene {
        Window("Mono Ray", id: "main") {
            MonoRayView(vm: vm)
                .onAppear {
                    DesktopMonoGun.shared.viewModel = vm
                    DesktopMonoGun.shared.registerHotKey()
                    MRDockIcon.showOpen()
                    if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                        window.titlebarAppearsTransparent = true
                        window.titleVisibility = .hidden
                        window.styleMask.insert(.fullSizeContentView)
                        window.backgroundColor = MRTheme.nsChassis
                        window.isMovableByWindowBackground = true
                    }
                }
        }
        .windowResizability(.contentSize)
        .defaultSize(width: MRTheme.windowWidth, height: MRTheme.windowHeight)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Escolher Imagem…") { vm.openFilePicker() }
                    .keyboardShortcut("o", modifiers: .command)
                Divider()
                Button(vm.savedURL != nil ? "Mostrar no Finder" : "Guardar ao Lado da Original") { vm.saveCurrent() }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(vm.currentResult == nil)
                Button("Guardar Como…") { vm.saveCurrentAs() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(vm.currentResult == nil)
            }
            CommandGroup(replacing: .pasteboard) {
                Button("Colar Imagem") { vm.pasteFromClipboard() }
                    .keyboardShortcut("v", modifiers: .command)
                Button("Copiar Cópia P&B") { vm.copyCurrentToClipboard() }
                    .keyboardShortcut("c", modifiers: .command)
                    .disabled(vm.currentResult == nil)
            }
            CommandMenu("Pistola") {
                Button(DesktopMonoGun.shared.aiming ? "Pousar Pistola" : "Pegar na Pistola") {
                    DesktopMonoGun.shared.toggle()
                }
                .keyboardShortcut("m", modifiers: [.option, .command])
                Divider()
                ForEach(FilmStock.allCases) { stock in
                    Button("\(stock.title) · \(stock.subtitle)") { vm.selectStock(stock) }
                }
            }
            CommandMenu("Dev") {
                Button(MRGridDebug.shared.isVisible ? "Esconder Grelha" : "Mostrar Grelha") {
                    MRGridDebug.shared.isVisible.toggle()
                }
                .keyboardShortcut("g", modifiers: [.option, .command])
            }
        }
    }
}

final class MonoRayDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.setActivationPolicy(.regular) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
