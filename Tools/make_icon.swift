// アプリアイコンを、ロゴと同じ線と丸だけで描いて PNG にする。
// 使い方: swift Tools/make_icon.swift App/Assets.xcassets/AppIcon.appiconset/icon.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024.0
// 透明な部分があると App Store で受けつけられないので、アルファなしで描く
let context = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!

func color(_ hex: Int) -> CGColor {
    CGColor(srgbRed: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, alpha: 1)
}

context.setFillColor(color(0x0B0B0F))
context.fill(CGRect(x: 0, y: 0, width: size, height: size))

// ロゴは120×120の座標で考える。アイコンの72%の大きさで真ん中に置く。
let scale = size * 0.72 / 120
context.translateBy(x: size / 2, y: size / 2)
context.scaleBy(x: scale, y: scale)
context.setLineCap(.round)

context.setStrokeColor(color(0x48484A))
context.setLineWidth(6)
context.setLineDash(phase: 0, lengths: [6, 8])
context.addArc(center: .zero, radius: 44, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
context.strokePath()

context.setLineDash(phase: 0, lengths: [])
context.setStrokeColor(color(0x2F5FE0))
context.setLineWidth(12)
context.addArc(center: .zero, radius: 44, startAngle: .pi / 2, endAngle: .pi / 2 - 300 * .pi / 180, clockwise: true)
context.strokePath()

context.setFillColor(color(0xFF8A3D))
context.fillEllipse(in: CGRect(x: -38.1 - 9, y: 22 - 9, width: 18, height: 18))

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, context.makeImage()!, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("書き出せませんでした") }
