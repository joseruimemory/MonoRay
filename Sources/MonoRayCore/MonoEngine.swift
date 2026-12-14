import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum FilmStock: String, CaseIterable, Identifiable, Sendable {
    case trix
    case hp5
    case ortho

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .trix: return "TRI-X"
        case .hp5: return "HP5"
        case .ortho: return "ORTHO"
        }
    }

    public var subtitle: String {
        switch self {
        case .trix: return "400 · Grão"
        case .hp5: return "Suave"
        case .ortho: return "Alto Contr."
        }
    }

    public var fileTag: String { rawValue }

    public var sonicPitchMultiplier: Double {
        switch self {
        case .trix: return 1.08
        case .hp5: return 0.96
        case .ortho: return 0.86
        }
    }

    /// Pesos de canal fotográfico (R, G, B)
    public var channelWeights: (r: Double, g: Double, b: Double) {
        switch self {
        case .trix: return (0.38, 0.50, 0.12)
        case .hp5: return (0.30, 0.56, 0.14)
        case .ortho: return (0.06, 0.58, 0.36)
        }
    }

    /// Contraste de curva S (1.0 = neutro)
    public var contrastSlope: Double {
        switch self {
        case .trix: return 1.24
        case .hp5: return 1.07
        case .ortho: return 1.42
        }
    }

    /// Intensidade de grão ótico de halogeneto de prata (quando ligado)
    public var grainStrength: Double {
        switch self {
        case .trix: return 13.0
        case .hp5: return 8.0
        case .ortho: return 11.0
        }
    }
}

public struct MonoOptions: Equatable, Sendable {
    public var stock: FilmStock
    public var grainEnabled: Bool
    public var borderEnabled: Bool

    public init(stock: FilmStock = .trix, grainEnabled: Bool = true, borderEnabled: Bool = false) {
        self.stock = stock
        self.grainEnabled = grainEnabled
        self.borderEnabled = borderEnabled
    }
}

public struct MonoResult: Sendable {
    public let sourceURL: URL
    public let outputURL: URL
    public let width: Int
    public let height: Int
    public let outputBytes: Int64
    public let stock: FilmStock
}

public enum MonoError: LocalizedError {
    case unreadableImage(URL)
    case renderFailed
    case writeFailed(URL)

    public var errorDescription: String? {
        switch self {
        case .unreadableImage(let u): return "Não foi possível ler: \(u.lastPathComponent)"
        case .renderFailed: return "Falha na revelação monocromática."
        case .writeFailed(let u): return "Não foi possível gravar: \(u.lastPathComponent)"
        }
    }
}

public enum MonoEngine {
    /// Carrega imagem já orientada segundo EXIF.
    public static func loadOrientedImage(from url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let w = (props?[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let h = (props?[kCGImagePropertyPixelHeight] as? Int) ?? 0
        let maxDim = max(w, h)
        if maxDim > 0 {
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxDim
            ]
            if let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
                return img
            }
        }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// Tabela de curva tonal S de câmara escura (0...255 -> 0...255).
    public static func buildToneLUT(stock: FilmStock) -> [UInt8] {
        var lut = [UInt8](repeating: 0, count: 256)
        let k = stock.contrastSlope
        let lift: Double = (stock == .trix) ? 0.015 : (stock == .hp5 ? 0.020 : 0.0)
        for i in 0..<256 {
            let x = Double(i) / 255.0
            // Curva S suave centrada em 0.48
            let centered = x - 0.48
            let curved = 0.48 + (tanh(centered * 2.2 * k) / tanh(1.1 * k)) * 0.50
            let y = max(0.0, min(1.0, lift + curved * (1.0 - lift)))
            lut[i] = UInt8(max(0, min(255, Int((y * 255.0).rounded()))))
        }
        return lut
    }

    /// Desenvolve `CGImage` para preto-e-branco fotográfico (sRGB, opcionalmente com grão e moldura 2% barita).
    public static func develop(image: CGImage, options: MonoOptions) throws -> CGImage {
        let w = image.width
        let h = image.height
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        var rgba = [UInt8](repeating: 0, count: w * h * 4)

        guard let readCtx = CGContext(
            data: &rgba, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw MonoError.renderFailed
        }
        readCtx.setFillColor(CGColor(colorSpace: cs, components: [1, 1, 1, 1])!)
        readCtx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        readCtx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

        let weights = options.stock.channelWeights
        let lut = buildToneLUT(stock: options.stock)
        let grainAmp = options.grainEnabled ? options.stock.grainStrength : 0.0
        var seed: UInt32 = 0x1999_0400 ^ UInt32(truncatingIfNeeded: w &* 73856093 ^ h &* 19349663)

        // Tom ligeiramente quente de papel de prata no Tri-X/HP5 e frio no Ortho
        let rTint = (options.stock == .ortho) ? -1 : 1
        let bTint = (options.stock == .ortho) ? 2 : -1

        for idx in stride(from: 0, to: rgba.count, by: 4) {
            let r = Double(rgba[idx])
            let g = Double(rgba[idx + 1])
            let b = Double(rgba[idx + 2])
            let luma = Int(max(0.0, min(255.0, r * weights.r + g * weights.g + b * weights.b)))
            var val = Int(lut[luma])

            if grainAmp > 0 {
                // Grão fotográfico gaussiano aproximado (mais visível nos tons médios, como película real)
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let n1 = Double((seed >> 16) & 0xFF) / 255.0
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let n2 = Double((seed >> 16) & 0xFF) / 255.0
                let gaussian = (n1 + n2 - 1.0)
                let midWeight = 1.0 - abs(Double(val) / 127.5 - 1.0) * 0.55
                val = max(0, min(255, val + Int((gaussian * grainAmp * midWeight).rounded())))
            }

            rgba[idx]     = UInt8(max(0, min(255, val + rTint)))
            rgba[idx + 1] = UInt8(val)
            rgba[idx + 2] = UInt8(max(0, min(255, val + bTint)))
            rgba[idx + 3] = 255
        }

        guard let developed = readCtx.makeImage() else {
            throw MonoError.renderFailed
        }

        guard options.borderEnabled else { return developed }

        let border = max(8, Int((Double(min(w, h)) * 0.025).rounded()))
        let outW = w + border * 2
        let outH = h + border * 2
        guard let framedCtx = CGContext(
            data: nil, width: outW, height: outH,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            throw MonoError.renderFailed
        }
        // Papel barita mate #F5F3EE
        framedCtx.setFillColor(CGColor(colorSpace: cs, components: [0.961, 0.953, 0.933, 1.0])!)
        framedCtx.fill(CGRect(x: 0, y: 0, width: outW, height: outH))

        let photoRect = CGRect(x: border, y: border, width: w, height: h)
        framedCtx.draw(developed, in: photoRect)
        // Linha fina de porta-negativos
        framedCtx.setStrokeColor(CGColor(colorSpace: cs, components: [0.12, 0.12, 0.12, 0.45])!)
        framedCtx.setLineWidth(1.0)
        framedCtx.stroke(photoRect.insetBy(dx: -0.5, dy: -0.5))

        guard let framed = framedCtx.makeImage() else {
            throw MonoError.renderFailed
        }
        return framed
    }

    public static func uniqueOutputURL(for sourceURL: URL, stock: FilmStock, in directory: URL? = nil) -> URL {
        let dir = directory ?? sourceURL.deletingLastPathComponent()
        let base = sourceURL.deletingPathExtension().lastPathComponent
        let first = dir.appendingPathComponent("\(base)-\(stock.fileTag).jpg")
        if !FileManager.default.fileExists(atPath: first.path) { return first }
        for n in 2...999 {
            let cand = dir.appendingPathComponent("\(base)-\(stock.fileTag)-\(n).jpg")
            if !FileManager.default.fileExists(atPath: cand.path) { return cand }
        }
        return dir.appendingPathComponent("\(base)-\(stock.fileTag)-\(Int(Date().timeIntervalSince1970)).jpg")
    }

    public static func process(
        url: URL,
        options: MonoOptions,
        outputDirectory: URL? = nil
    ) throws -> MonoResult {
        guard let source = loadOrientedImage(from: url) else {
            throw MonoError.unreadableImage(url)
        }
        let developed = try develop(image: source, options: options)
        let outURL = uniqueOutputURL(for: url, stock: options.stock, in: outputDirectory)
        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw MonoError.writeFailed(outURL)
        }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.92]
        CGImageDestinationAddImage(dest, developed, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw MonoError.writeFailed(outURL)
        }
        let bytes = (try? FileManager.default.attributesOfItem(atPath: outURL.path)[.size] as? Int64) ?? 0
        return MonoResult(
            sourceURL: url,
            outputURL: outURL,
            width: developed.width,
            height: developed.height,
            outputBytes: bytes,
            stock: options.stock
        )
    }
}
