import AppKit
import ImageIO

// A single-window image can be taken slightly later than the screen freeze.
// Compare the overlap and each marked neighbourhood before keeping it.
struct WindowSnapshot {
    let png: Data
    private let sampleArea: CGRect
    private let cols: Int
    private let rows: Int
    private let samples: [UInt8] // 0 = obscured, 1 = agreement, 2 = changed

    static func file(in folder: URL, number: Int) -> URL {
        folder.appendingPathComponent("source-window-\(number).png")
    }

    init?(window: CGImage, frozen: CGImage, screen: CGSize, fragment: WindowFragment) {
        let display = CGRect(origin: .zero, size: screen)
        let visible = display.intersection(fragment.frame)
        guard !visible.isEmpty, !visible.isInfinite else { return nil }
        let width = min(480, Int(ceil(visible.width / 4)))
        let height = min(400, Int(ceil(visible.height / 4)))
        let sx = CGFloat(width) / visible.width, sy = CGFloat(height) / visible.height
        func sample(_ image: CGImage, in bounds: CGRect) -> [UInt8]? {
            guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width*4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: (bounds.minX-visible.minX)*sx, y: (visible.maxY-bounds.maxY)*sy,
                                      width: bounds.width*sx, height: bounds.height*sy))
            return Array(UnsafeBufferPointer(start: ctx.data!.assumingMemoryBound(to: UInt8.self), count: width*height*4))
        }
        guard let a = sample(frozen, in: display), let b = sample(window, in: fragment.frame) else { return nil }
        var grid = [UInt8](repeating: 0, count: width*height)
        var matched = 0, total = 0
        let masks = fragment.blockers.map { $0.insetBy(dx: -2, dy: -2) }
        for y in 0..<height {
            for x in 0..<width {
                let p = CGPoint(x: visible.minX+(CGFloat(x)+0.5)/sx, y: visible.minY+(CGFloat(y)+0.5)/sy)
                if masks.contains(where: { $0.contains(p) }) { continue }
                let i = y*width+x, offset = 4*i
                let similar = b[offset+3] > 220 && (0..<3).allSatisfy { abs(Int(a[offset+$0])-Int(b[offset+$0])) <= 32 }
                grid[i] = similar ? 1 : 2
                total += 1
                if similar { matched += 1 }
            }
        }
        // Allow focus tint, shadows and small animations, reject a different page.
        guard total >= 16, matched * 100 >= total * 85, !Task.isCancelled,
              let data = NSBitmapImageRep(cgImage: window).representation(using: .png, properties: [:]) else { return nil }
        png = data
        samples = grid
        sampleArea = visible
        cols = width
        rows = height
    }

    func agrees(at point: CGPoint) -> Bool {
        guard sampleArea.contains(point) else { return false }
        let x = Int((point.x-sampleArea.minX)*CGFloat(cols)/sampleArea.width)
        let y = Int((point.y-sampleArea.minY)*CGFloat(rows)/sampleArea.height)
        var total = 0, matched = 0
        for row in max(0,y-5)...min(rows-1,y+5) {
            for col in max(0,x-5)...min(cols-1,x+5) {
                let value = samples[row*cols+col]
                if value != 0 { total += 1 }
                if value == 1 { matched += 1 }
            }
        }
        return total >= 4 && matched * 100 >= total * 82
    }
}

// Resolve once per copy or preview. A text-only task never opens the file.
final class WindowSourceFile {
    private let url: URL
    private let frame: CGRect
    init(folder: URL, number: Int, frame: CGRect) {
        url = WindowSnapshot.file(in: folder, number: number)
        self.frame = frame
    }
    lazy var image: CGImage? = {
        // Keep compressed sources in multi-record previews, decode on draw.
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard FileManager.default.fileExists(atPath: url.path),
              let source = CGImageSourceCreateWithURL(url as CFURL, options),
              CGImageSourceGetStatus(source) == .statusComplete,
              let image = CGImageSourceCreateImageAtIndex(source, 0, options),
              abs(CGFloat(image.width) * frame.height - CGFloat(image.height) * frame.width) <= max(frame.width, frame.height)
        else { return nil }
        return image
    }()
}

extension WindowFragment {
    // Draw over the original pixels before any interpolation. Rectangles use
    // top-left display coordinates, whereas the bitmap context uses bottom-left.
    func masked(_ image: CGImage, crop: CGRect) -> CGImage? {
        guard !blockers.isEmpty else { return image }
        let width = image.width, height = image.height
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let sx = CGFloat(width)/crop.width, sy = CGFloat(height)/crop.height
        ctx.setFillColor(gray: 0.13, alpha: 1)
        for blocker in blockers {
            let box = CGRect(x: (blocker.minX-crop.minX)*sx, y: (crop.maxY-blocker.maxY)*sy,
                             width: blocker.width*sx, height: blocker.height*sy)
            ctx.fill(box.insetBy(dx: -1, dy: -1).integral)
        }
        return ctx.makeImage()
    }
}
