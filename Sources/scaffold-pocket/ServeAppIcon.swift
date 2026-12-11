/*
 * Copyright 2026 Async-IO.org
 * Modified 2026 by Scaffold LLC for Scaffold Pocket.
 *
 * Licensed under the Apache License, Version 2.0 (the "License"); you may not
 * use this file except in compliance with the License. You may obtain a copy of
 * the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS, WITHOUT
 * WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the
 * License for the specific language governing permissions and limitations under
 * the License.
 */
// ABOUTME: Draws Scaffold's mark (a three-face cube) with Core Graphics and writes it as an .icns file.
// ABOUTME: The icon of Scaffold Pocket's app bundles in the privacy panes and Background Items, and the Claude extension's PNG.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The serve agent's icon: Scaffold's mark on a paper square, drawn from the
/// mark's own path data so the binary carries no image file of its own.
enum ServeAppIcon {

    /// The icon's coordinate space: a 128 x 128 viewBox, y pointing down.
    static let viewBox: CGFloat = 128

    /// Pixel sizes written into the .icns: the ones ImageIO's ICNS writer
    /// keeps (it drops 64 and 1024), which System Settings picks from.
    static let pixelSizes = [16, 32, 128, 256, 512]

    /// An icon file could not be written.
    struct WriteError: Error, LocalizedError {
        let path: String
        var errorDescription: String? { "the icon could not be written to \(path)" }
    }

    private static func color(_ hex: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }

    private static let paper = color(0xf4f3f0)
    private static let face = color(0x464644)

    /// One step of a face's outline, in the mark's own 40 x 40 space.
    private enum Step {
        case move(CGFloat, CGFloat)
        case line(CGFloat, CGFloat)
        case quad(CGFloat, CGFloat, CGFloat, CGFloat)
    }

    /// The mark's three faces: top, left and right, as in its SVG.
    private static let faces: [[Step]] = [
        [.move(18.55, 9.05), .quad(20, 8.2, 21.45, 9.05), .line(28.75, 13.25), .quad(30.2, 14.1, 28.75, 14.95),
         .line(21.45, 19.15), .quad(20, 20, 18.55, 19.15), .line(11.25, 14.95), .quad(9.8, 14.1, 11.25, 13.25)],
        [.move(11.25, 14.95), .line(18.55, 19.15), .quad(20, 20, 20, 21.65), .line(20, 30.15),
         .quad(20, 31.8, 18.55, 30.95), .line(11.25, 26.75), .quad(9.8, 25.9, 9.8, 24.25), .line(9.8, 15.75),
         .quad(9.8, 14.1, 11.25, 14.95)],
        [.move(21.45, 19.15), .line(28.75, 14.95), .quad(30.2, 14.1, 30.2, 15.75), .line(30.2, 24.25),
         .quad(30.2, 25.9, 28.75, 26.75), .line(21.45, 30.95), .quad(20, 31.8, 20, 30.15), .line(20, 21.65),
         .quad(20, 20, 21.45, 19.15)],
    ]

    /// How many icon units one unit of the mark covers, and where the mark's
    /// centre (20, 20) lands: the middle of the icon.
    private static let markScale: CGFloat = 3
    static func iconPoint(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: viewBox / 2 + (x - 20) * markScale, y: viewBox / 2 + (y - 20) * markScale)
    }

    private static func path(_ steps: [Step]) -> CGPath {
        let path = CGMutablePath()
        for step in steps {
            switch step {
            case .move(let x, let y): path.move(to: iconPoint(x, y))
            case .line(let x, let y): path.addLine(to: iconPoint(x, y))
            case .quad(let cx, let cy, let x, let y): path.addQuadCurve(to: iconPoint(x, y), control: iconPoint(cx, cy))
            }
        }
        path.closeSubpath()
        return path
    }

    /// The icon at `pixels` x `pixels`, or nil when no bitmap context could be made.
    static func image(pixels: Int) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let scale = CGFloat(pixels) / viewBox
        // The SVG's y axis points down; Core Graphics' points up.
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: scale, y: -scale)

        context.addPath(CGPath(roundedRect: CGRect(x: 6, y: 6, width: 116, height: 116),
                               cornerWidth: 28, cornerHeight: 28, transform: nil))
        context.setFillColor(paper)
        context.fillPath()

        context.setStrokeColor(paper)
        context.setLineWidth(2.2 * markScale)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for steps in faces {
            context.addPath(path(steps))
            context.setFillColor(face)
            context.drawPath(using: .fillStroke)
        }
        return context.makeImage()
    }

    /// Write the icon at every size in `pixelSizes` as one .icns file.
    ///
    /// - Throws: `WriteError` when a size cannot be drawn or the file cannot be written.
    static func writeICNS(to path: String) throws {
        let url = URL(fileURLWithPath: path)
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.icns.identifier as CFString, pixelSizes.count, nil) else {
            throw WriteError(path: path)
        }
        for pixels in pixelSizes {
            guard let image = image(pixels: pixels) else { throw WriteError(path: path) }
            CGImageDestinationAddImage(destination, image, nil)
        }
        guard CGImageDestinationFinalize(destination) else { throw WriteError(path: path) }
    }

    /// Write the icon as one PNG of `pixels` x `pixels`: the image an MCP
    /// Bundle manifest names as its `icon`.
    ///
    /// - Throws: `WriteError` when the icon cannot be drawn or the file cannot be written.
    static func writePNG(to path: String, pixels: Int) throws {
        guard let image = image(pixels: pixels),
              let destination = CGImageDestinationCreateWithURL(
                URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw WriteError(path: path)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw WriteError(path: path) }
    }
}
