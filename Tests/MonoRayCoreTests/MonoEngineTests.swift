import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import MonoRayCore

final class MonoEngineTests: XCTestCase {
    private func makeTestColorImage(width: Int, height: Int) throws -> URL {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        // Metade esquerda vermelha, metade direita azul
        ctx.setFillColor(CGColor(colorSpace: cs, components: [0.92, 0.14, 0.12, 1.0])!)
        ctx.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        ctx.setFillColor(CGColor(colorSpace: cs, components: [0.12, 0.24, 0.92, 1.0])!)
        ctx.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        let img = ctx.makeImage()!

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("monoray-test-\(UUID().uuidString).png")
        let dest = CGImageDestinationCreateWithURL(tmp as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, img, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return tmp
    }

    private func samplePixel(in image: CGImage, x: Int, y: Int) -> (UInt8, UInt8, UInt8) {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        var rgba = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let ctx = CGContext(data: &rgba, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let idx = (y * image.width + x) * 4
        return (rgba[idx], rgba[idx + 1], rgba[idx + 2])
    }

    func testDevelopMonochromeAndDistinctStocks() throws {
        let srcURL = try makeTestColorImage(width: 120, height: 80)
        defer { try? FileManager.default.removeItem(at: srcURL) }

        let srcImg = try XCTUnwrap(MonoEngine.loadOrientedImage(from: srcURL))
        let trix = try MonoEngine.develop(image: srcImg, options: MonoOptions(stock: .trix, grainEnabled: false, borderEnabled: false))
        let ortho = try MonoEngine.develop(image: srcImg, options: MonoOptions(stock: .ortho, grainEnabled: false, borderEnabled: false))

        let (tr, tg, tb) = samplePixel(in: trix, x: 20, y: 40)
        // Quase neutro (máximo ±2 do tom de papel de prata)
        XCTAssertLessThanOrEqual(abs(Int(tr) - Int(tg)), 2)
        XCTAssertLessThanOrEqual(abs(Int(tg) - Int(tb)), 2)

        // Ortho é cego ao vermelho: metade esquerda vermelha fica substancialmente mais escura em Ortho do que em Tri-X
        let (_, orthoRedG, _) = samplePixel(in: ortho, x: 20, y: 40)
        XCTAssertLessThan(orthoRedG, tg)
    }

    func testBorderExpandsDimensionsAndFileWrites() throws {
        let srcURL = try makeTestColorImage(width: 200, height: 100)
        let outDir = FileManager.default.temporaryDirectory.appendingPathComponent("monoray-out-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: srcURL)
            try? FileManager.default.removeItem(at: outDir)
        }

        let res = try MonoEngine.process(
            url: srcURL,
            options: MonoOptions(stock: .hp5, grainEnabled: true, borderEnabled: true),
            outputDirectory: outDir
        )
        XCTAssertGreaterThan(res.width, 200)
        XCTAssertGreaterThan(res.height, 100)
        XCTAssertTrue(res.outputURL.lastPathComponent.hasSuffix("-hp5.jpg"))
        XCTAssertGreaterThan(res.outputBytes, 500)
    }
}
