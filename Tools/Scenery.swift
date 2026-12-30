import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Original backgrounds for Framewell. Work in top-left design points, then
// render the art once at 2× for the app and the export compositor.
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let size = CGRect(x: 0, y: 0, width: 1600, height: 1200)
let mult: CGFloat = 2
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
func ink(_ rgb: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: a)
}
struct Seed {
    var n: UInt64
    mutating func float(_ low: CGFloat = 0, _ high: CGFloat = 1) -> CGFloat {
        n ^= n >> 12; n ^= n << 25; n ^= n >> 27
        return low + CGFloat((n &* 2685821657736338717) >> 32) / 4294967296 * (high - low)
    }
}
func render(_ name: String, draw: (CGContext) -> Void) throws {
    let c = CGContext(data: nil, width: Int(size.width * mult), height: Int(size.height * mult), bitsPerComponent: 8,
                      bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: size.height * mult)
    c.scaleBy(x: mult, y: -mult)
    c.setLineCap(.round)
    draw(c)
    var noise = Seed(n: 2104)
    let buffer = c.data!.assumingMemoryBound(to: UInt8.self)
    for y in 0..<c.height {
        for x in 0..<c.width {
            let index = y * c.bytesPerRow + x * 4
            let value = Int(noise.float(-6.5, 6.5) + noise.float(-6.5, 6.5))
            for component in 0...2 {
                buffer[index + component] = UInt8(clamping: Int(buffer[index + component]) + value)
            }
        }
    }
    let url = destination.appendingPathComponent("\(name).jpg")
    let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(file, c.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.965] as CFDictionary)
    guard CGImageDestinationFinalize(file) else { fatalError("Couldn't write art") }
    print(url.path)
}

extension CGContext {
    func wash(_ colors: [CGColor], from: CGPoint, to: CGPoint, stops: [CGFloat]? = nil) {
        let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops)!
        drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    func light(_ color: Int, _ alpha: CGFloat, at p: CGPoint, width: CGFloat, height: CGFloat) {
        saveGState()
        translateBy(x: p.x, y: p.y)
        scaleBy(x: width, y: height)
        let palette = [ink(color, alpha), ink(color, alpha * 0.54), ink(color, 0)]
        let gradient = CGGradient(colorsSpace: space, colors: palette as CFArray, locations: [0, 0.4, 1])!
        drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
        restoreGState()
    }
    func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: CGColor) {
        setFillColor(color)
        fillEllipse(in: CGRect(x: x-r, y: y-r, width: r*2, height: r*2))
    }
    func curve(_ x1: CGFloat,_ y1: CGFloat, _ x2: CGFloat,_ y2: CGFloat, _ x3: CGFloat,_ y3: CGFloat) {
        addCurve(to: .init(x: x3, y: y3), control1: .init(x: x1, y: y1), control2: .init(x: x2, y: y2))
    }
    func sail(_ x: CGFloat, _ y: CGFloat, scale: CGFloat) {
        saveGState()
        translateBy(x: x, y: y)
        scaleBy(x: scale, y: scale)
        setFillColor(ink(0x152F40))
        move(to: .init(x: -26, y: 0))
        addLine(to: .init(x: 29, y: -1))
        addLine(to: .init(x: 21, y: 6))
        addLine(to: .init(x: -18, y: 6))
        fillPath()
        setFillColor(ink(0xFFF6D1))
        move(to: .init(x: -3, y: -75))
        addLine(to: .init(x: -3, y: -7))
        addLine(to: .init(x: -24, y: -7))
        curve(-15,-22,-12,-51,-3,-75)
        fillPath()
        setFillColor(ink(0xFFAB58))
        move(to: .init(x: 0, y: -66))
        addLine(to: .init(x: 0, y: -7))
        addLine(to: .init(x: 23, y: -8))
        curve(13,-18,6,-42,0,-66)
        fillPath()
        for i in 0..<9 {
            let y = CGFloat(i) * 4 + 8
            setFillColor(ink(0xFFE7AA, 0.57 - CGFloat(i) * 0.053))
            fill(.init(x: sin(y)*4-15+CGFloat(i), y:y, width:31-CGFloat(i)*2, height:2))
        }
        restoreGState()
    }
}

func coast(_ c: CGContext, twilight: Bool) {
    var random = Seed(n: 6781)
    let horizon: CGFloat = 709
    let sun = CGPoint(x: 798, y: 476)
    let day = [0x086584,0x38ACB8,0x9FE3D7,0xFFE5A6,0xFFAB61]
    let night = [0x111B46,0x3B4287,0xA081BF,0xFCA693,0xFFB16B]
    c.wash((twilight ? night : day).map { ink($0) }, from: .init(x: 770,y: 0), to: .init(x: 850,y: 738),stops: [0,0.29,0.55,0.82,1])
    c.light(0xFFD572,twilight ? 0.47 : 0.74,at: sun, width: 366, height: 338)
    c.light(0xFFF7CD,0.48,at: sun, width: 185, height: 184)
    for _ in 0..<(twilight ? 210 : 62) {
        let p = CGPoint(x: random.float(0,1600), y: random.float(0,405))
        let radius = random.float(0.55,1.85)
        c.dot(p.x, p.y, radius, ink(0xFFFFF0,random.float(0.31,0.8)))
    }
    for (x, y, a) in [(621.0,183.0,5.6),(931.0,278.0,3.9),(1118.0,127.0,4.7),(756.0,86.0,3.0),(487.0,322.0,4.2)] {
        c.setFillColor(ink(0xFFFFFF,0.86))
        c.move(to:.init(x:x, y:y-a*1.7))
        c.curve(x+a*0.1,y-a*0.2,x+a*0.17,y-a*0.15,x+a,y)
        c.curve(x+a*0.17,y+a*0.15,x+a*0.1,y+a*0.2,x,y+a*1.7)
        c.curve(x-a*0.1,y+a*0.2,x-a*0.17,y+a*0.15,x-a,y)
        c.curve(x-a*0.17,y-a*0.15,x-a*0.1,y-a*0.2,x,y-a*1.7)
        c.fillPath()
    }
    c.saveGState()
    c.addEllipse(in: CGRect(x: sun.x-93,y: sun.y-93,width:186,height:186))
    c.clip()
    c.wash([ink(0xFFF898),ink(0xFFB046),ink(0xFF6C39)],from:.init(x:790,y:sun.y-93),to:.init(x:809,y:sun.y+93))
    c.restoreGState()
    // Thin backlit clouds, narrowing into the afternoon haze.
    for (x,y,w,h,a) in [(400.0,320.0,243.0,5.0,0.31),(479.0,324.0,202.0,1.5,0.55),(861.0,433.0,310.0,5.0,0.65),(1065.0,426.0,188.0,3.0,0.75),(574.0,522.0,193.0,3.0,0.71),(567.0,532.0,274.0,5.0,0.59),(770.0,557.0,175.0,1.3,0.76)] {
        c.light(0xFFF8D6,a,at:.init(x:x,y:y),width:w/2,height:h)
    }
    for (x, y, k) in [(666.0,391.0,1.0),(630.0,410.0,0.7),(695.0,378.0,0.65),(936.0,500.0,0.55)] {
        c.saveGState()
        c.translateBy(x:x,y:y)
        c.scaleBy(x:k,y:k)
        c.setStrokeColor(ink(0x133E4C,0.89))
        c.setLineWidth(2.7)
        c.move(to:.init(x:-13,y:-5)); c.curve(-9,-6,-2,-3,0,1); c.curve(1,-4,6,-8,12,-9); c.strokePath()
        c.restoreGState()
    }
    // Successive headlands use different profiles so the sea has a clear opening.
    func ridge(_ profile: [(CGFloat, CGFloat)], _ top: Int, _ bottom: Int, rough: CGFloat, base: CGFloat, trees: Bool = false) {
        var samples = [CGPoint]()
        var segment = 1
        let phase = random.float(0,7)
        let a = Int(profile[0].0), b = Int(profile.last!.0)
        for i in a...b {
            let x = CGFloat(i)
            if x > profile[segment].0 { segment += 1 }
            let p = profile[segment-1], q = profile[segment]
            let t = (x - p.0) / (q.0-p.0)
            let roughness = sin(x*0.048+phase)*0.42 + sin(x*0.098+phase*2)*0.24 + sin(x*0.257+phase)*0.13 + random.float(-0.15,0.15)
            let y = p.1 + (q.1-p.1)*t + roughness*rough
            samples.append(.init(x:x, y:y))
        }
        if trees {
            for p in samples where random.float() < 0.21 {
                let h = random.float(5, 54), w = h*random.float(0.115,0.22)
                c.setFillColor(ink(top))
                c.move(to: .init(x:p.x,y:p.y-h))
                for j in 1...10 {
                    let t = CGFloat(j)/10
                    c.addLine(to:.init(x:p.x+w*t*random.float(0.65,1.12),y:p.y-h*(1-t)))
                    c.addLine(to:.init(x:p.x+w*t*0.35,y:p.y-h*(1-t)+0.4))
                }
                c.addLine(to:.init(x:p.x,y:p.y+5))
                for j in (1...10).reversed() {
                    let t = CGFloat(j)/10
                    c.addLine(to:.init(x:p.x-w*t*random.float(0.65,1.12),y:p.y-h*(1-t)))
                    c.addLine(to:.init(x:p.x-w*t*0.29,y:p.y-h*(1-t)-3))
                }
                c.fillPath()
            }
        }
        c.saveGState()
        c.addLines(between:samples)
        c.addLine(to:.init(x:CGFloat(b),y:base)); c.addLine(to:.init(x:CGFloat(a),y:base)); c.closePath(); c.clip()
        let high = samples.map(\.y).min()!
        c.wash([ink(top),ink(bottom)],from:.init(x:790,y:high),to:.init(x:790,y:base))
        c.restoreGState()
    }
    let far = twilight ? [0xA96F91,0xF6A585,0x644D87,0xC38194,0x413F76,0x585586] : [0x72BDB3,0xF4D69B,0x3A9EA7,0x9DD5BB,0x168193,0x59BAB3]
    ridge([(-2,427),(373,476),(468,529),(516,497),(670,586),(765,615),(833,589),(901,577),(1090,456),(1604,332)],far[0],far[1],rough:9,base:horizon)
    ridge([(-2,380),(408,493),(481,461),(584,541),(656,557),(708,593),(767,639),(842,665),(882,702)],far[2],far[3],rough:8,base:horizon)
    ridge([(740,710),(808,666),(866,651),(969,566),(1000,567),(1120,472),(1240,385),(1602,300)],far[2],far[3],rough:12,base:horizon)
    ridge([(-2,408),(402,487),(494,571),(597,593),(653,630),(703,668),(752,683),(804,709)],far[4],far[5],rough:9,base:horizon)
    let water = twilight ? [0xFEB780,0xAF6E9D,0x4C579C,0x192E67] : [0xA1E5D3,0x45CBC2,0x138C9D,0x004564]
    c.saveGState()
    c.clip(to:.init(x:0,y:horizon,width:1600,height:1200-horizon))
    c.wash(water.map {ink($0)},from:.init(x:800,y:horizon),to:.init(x:800,y:1190))
    c.light(0xFFDA84,0.99,at:.init(x:794,y:horizon),width:172,height:186)
    for _ in 0..<3000 {
        let y = random.float(horizon,1200)
        let w = random.float(4,79)
        c.setFillColor(ink(random.float()<0.5 ? 0xFFFFD8 : 0x0A3751, random.float(0.03,0.16)))
        c.fill(.init(x:random.float(0,1600),y:y,width:w,height:random.float(0.45,2.2)))
    }
    for _ in 0..<550 {
        let t = random.float()
        let x = 794 + random.float(-1,1)*random.float(0,124)*(1.3-t)
        c.setFillColor(ink(0xFFF8BA,random.float(0.15,1)*(1-t)))
        c.fill(.init(x:x,y:horizon+200*t,width:random.float(1,49),height:random.float(0.7,3.7)))
    }
    c.restoreGState()
    let bluff = twilight ? [0x484376,0x372F59,0x262348,0x171633,0x161333,0x080E22] : [0x116E7C,0x08556C,0x0B4B5B,0x062C48,0x07343C,0x04192F]
    ridge([(899,743),(921,711),(1003,660),(1113,585),(1222,427),(1602,452)],bluff[0],bluff[1],rough:7,base:745)
    ridge([(-2,541),(440,613),(560,662),(621,707),(668,715),(701,763)],bluff[0],bluff[1],rough:7,base:765)
    c.sail(864,798,scale:0.85)
    ridge([(-2,453),(279,599),(394,682),(465,755),(502,769),(568,808),(606,856),(635,900),(703,948)],bluff[2],bluff[3],rough:11,base:950,trees:true)
    ridge([(792,1201),(823,1147),(854,1121),(904,1044),(969,989),(1013,927),(1081,863),(1252,688),(1602,570)],bluff[2],bluff[3],rough:14,base:1210,trees:true)
    ridge([(-2,588),(356,803),(504,921),(543,936),(609,1025),(677,1048),(709,1115),(819,1203)],bluff[4],bluff[5],rough:14,base:1210,trees:true)
    ridge([(967,1204),(991,1119),(1089,1020),(1148,932),(1271,867),(1601,626)],bluff[4],bluff[5],rough:10,base:1210,trees:true)
}
try render("Headlands") { coast($0, twilight: false) }
try render("Afterglow") { coast($0, twilight: true) }
