import AppKit
import Foundation
import MonoRayCore
import UniformTypeIdentifiers

@Observable
@MainActor
final class MonoRayViewModel {
    var selectedStock: FilmStock = .trix {
        didSet {
            MRSoundEngine.shared.playClick(pitch: selectedStock.sonicPitchMultiplier)
            DesktopMonoGun.shared.refreshHUD()
        }
    }
    var grainEnabled: Bool = true {
        didSet { MRSoundEngine.shared.playClick(pitch: grainEnabled ? 1.06 : 0.92) }
    }
    var borderEnabled: Bool = false {
        didSet { MRSoundEngine.shared.playClick(pitch: borderEnabled ? 1.04 : 0.94) }
    }
    var isMuted: Bool = false {
        didSet { MRSoundEngine.shared.isMuted = isMuted }
    }

    var sourceURL: URL?
    var originalPreview: NSImage?
    var currentResult: MonoResult?
    var savedURL: URL?
    var developedPreview: NSImage?
    var isZapping: Bool = false
    var showChamberFlash: Bool = false
    var flashID = UUID()
    var statusBanner: String?
    var lifetimePrints: Int = UserDefaults.standard.integer(forKey: "monoray.lifetime")

    private let sessionFolder: URL = {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MonoRay-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    var options: MonoOptions {
        MonoOptions(stock: selectedStock, grainEnabled: grainEnabled, borderEnabled: borderEnabled)
    }

    var specLine: String {
        let grain = grainEnabled ? "Grão ON" : "Sem grão"
        let border = borderEnabled ? " · Moldura 2%" : ""
        return "\(selectedStock.title) · \(selectedStock.subtitle) · \(grain)\(border)"
    }

    var canZap: Bool { sourceURL != nil && !isZapping }

    func selectStock(_ stock: FilmStock) {
        selectedStock = stock
        if sourceURL != nil { zapCurrent() }
    }

    func toggleGrain() {
        grainEnabled.toggle()
        if sourceURL != nil { zapCurrent() }
    }

    func toggleBorder() {
        borderEnabled.toggle()
        if sourceURL != nil { zapCurrent() }
    }

    func loadSourceURL(_ url: URL, autoFire: Bool = true) {
        guard let ut = UTType(filenameExtension: url.pathExtension), ut.conforms(to: .image) else {
            statusBanner = "Ficheiro não é imagem"
            return
        }
        sourceURL = url
        originalPreview = NSImage(contentsOf: url)
        currentResult = nil
        savedURL = nil
        developedPreview = nil
        statusBanner = nil
        if autoFire { zapCurrent() }
    }

    func zapCurrent() {
        guard let url = sourceURL, !isZapping else { return }
        isZapping = true
        let opts = options
        let outDir = sessionFolder

        MRSoundEngine.shared.playZap(pitch: opts.stock.sonicPitchMultiplier)
        flashID = UUID()
        showChamberFlash = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.showChamberFlash = false }

        Task.detached(priority: .userInitiated) {
            do {
                let res = try MonoEngine.process(url: url, options: opts, outputDirectory: outDir)
                let preview = NSImage(contentsOf: res.outputURL)
                await MainActor.run {
                    self.currentResult = res
                    self.savedURL = nil
                    self.developedPreview = preview
                    self.lifetimePrints += 1
                    UserDefaults.standard.set(self.lifetimePrints, forKey: "monoray.lifetime")
                    let kb = max(1, res.outputBytes / 1024)
                    self.statusBanner = "\(res.stock.title) · \(kb) KB"
                    self.isZapping = false
                }
            } catch {
                await MainActor.run {
                    self.statusBanner = error.localizedDescription
                    self.isZapping = false
                }
            }
        }
    }

    func zapDesktopURL(_ url: URL, completion: @escaping @MainActor (Result<MonoResult, Error>) -> Void) {
        let opts = options
        Task.detached(priority: .userInitiated) {
            do {
                let res = try MonoEngine.process(url: url, options: opts)
                let orig = NSImage(contentsOf: url)
                let out = NSImage(contentsOf: res.outputURL)
                await MainActor.run {
                    self.sourceURL = url
                    self.originalPreview = orig
                    self.currentResult = res
                    self.savedURL = res.outputURL
                    self.developedPreview = out
                    self.lifetimePrints += 1
                    UserDefaults.standard.set(self.lifetimePrints, forKey: "monoray.lifetime")
                    let kb = max(1, res.outputBytes / 1024)
                    self.statusBanner = "\(res.stock.title) · \(kb) KB"
                    completion(.success(res))
                }
            } catch {
                await MainActor.run { completion(.failure(error)) }
            }
        }
    }

    func openFilePicker() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { loadSourceURL(url, autoFire: true) }
    }

    func pasteFromClipboard() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], let first = urls.first {
            loadSourceURL(first, autoFire: true); return
        }
        if let img = NSImage(pasteboard: pb), let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("monoray-clip-\(Int(Date().timeIntervalSince1970)).png")
            if (try? png.write(to: tmp)) != nil { loadSourceURL(tmp, autoFire: true) }
        }
    }

    func copyCurrentToClipboard() {
        guard let url = currentResult?.outputURL, let img = NSImage(contentsOf: url) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([img, url as NSURL])
        statusBanner = "Copiado para o Clipboard"
    }

    func saveCurrent() {
        if let savedURL {
            NSWorkspace.shared.activateFileViewerSelecting([savedURL])
            return
        }
        guard let res = currentResult else { return }
        if NSEvent.modifierFlags.contains(.option) {
            saveCurrentAs()
            return
        }
        let tmpPath = FileManager.default.temporaryDirectory.standardizedFileURL.path
        guard let src = sourceURL, !src.standardizedFileURL.path.hasPrefix(tmpPath) else {
            saveCurrentAs()
            return
        }
        let dest = MonoEngine.uniqueOutputURL(for: src, stock: res.stock, in: src.deletingLastPathComponent())
        if (try? FileManager.default.copyItem(at: res.outputURL, to: dest)) != nil {
            savedURL = dest
            MRSoundEngine.shared.playClick(pitch: 1.12)
            statusBanner = "Guardado: \(dest.lastPathComponent)"
        }
    }

    func saveCurrentAs() {
        guard let res = currentResult else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.jpeg]
        panel.nameFieldStringValue = res.outputURL.lastPathComponent
        if panel.runModal() == .OK, let dst = panel.url {
            try? FileManager.default.removeItem(at: dst)
            if (try? FileManager.default.copyItem(at: res.outputURL, to: dst)) != nil {
                savedURL = dst
                MRSoundEngine.shared.playClick(pitch: 1.12)
                statusBanner = "Guardado: \(dst.lastPathComponent)"
            }
        }
    }

    func clearChamber() {
        sourceURL = nil; originalPreview = nil; currentResult = nil; savedURL = nil; developedPreview = nil; statusBanner = nil
    }
}
