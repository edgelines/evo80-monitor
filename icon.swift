// 앱 아이콘을 그린다. build.sh 가 `swift icon.swift <폴더.iconset>` 으로 부른다.
// 겹쳐 찍힌 키캡 두 개: 한 번 눌렀는데 두 번 들어온 입력이다.
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func box(_ g: CGContext, _ x: CGFloat, _ y: CGFloat, _ side: CGFloat, radius: CGFloat, _ fill: CGColor) {
    g.setFillColor(fill)
    g.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: side, height: side), cornerWidth: radius, cornerHeight: radius, transform: nil))
    g.fillPath()
}

/// 1024 칸 기준 좌표. 바탕은 macOS 아이콘 틀(가운데 824칸)에 맞춘다.
func icon(_ pixels: Int) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let g = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    g.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil))
    g.clip()
    let shade = CGGradient(colorsSpace: space, colors: [color(0x2F6F73), color(0x10292E)] as CFArray, locations: nil)!
    g.drawLinearGradient(shade, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    box(g, 392, 392, 400, radius: 84, color(0xFF7A59))
    box(g, 232, 232, 400, radius: 84, color(0x0B1D21))
    box(g, 244, 252, 376, radius: 76, color(0xF4F1EA))
    box(g, 292, 316, 280, radius: 56, color(0xFFFFFF))
    return g.makeImage()!
}

let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    // 16·32 픽셀 그림을 넣으면 macOS 가 회색 테두리를 씌운다. 빼 두면 큰 그림을 줄여 보여 준다.
    for scale in [1, 2] where points > 32 || scale == 2 {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        let png = NSBitmapImageRep(cgImage: icon(points * scale)).representation(using: .png, properties: [:])!
        try png.write(to: folder.appending(path: name))
    }
}
