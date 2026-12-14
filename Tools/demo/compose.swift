// Composes the demo video: the recorded simulator screen inside a phone
// outline on the brand-green background, with captions beside it, title and
// end cards, and the soundtrack. Apple frameworks only.
//
//   swift Tools/demo/compose.swift screen.mov soundtrack.wav timeline.json AppIcon.png out.mp4

import AppKit
import AVFoundation
import CoreImage

struct Caption: Decodable { let start: Double, end: Double, text: String }
struct Timeline: Decodable { let titleEnd: Double, endStart: Double, duration: Double, captions: [Caption] }

let args = CommandLine.arguments
guard args.count == 6 else {
    print("usage: compose.swift screen.mov soundtrack.wav timeline.json icon.png out.mp4")
    exit(1)
}
let (videoURL, audioURL) = (URL(fileURLWithPath: args[1]), URL(fileURLWithPath: args[2]))
let timeline = try JSONDecoder().decode(Timeline.self, from: Data(contentsOf: URL(fileURLWithPath: args[3])))
let icon = NSImage(contentsOfFile: args[4])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let outURL = URL(fileURLWithPath: args[5])
try? FileManager.default.removeItem(at: outURL)

let width = 1920, height = 1080, fps = 30.0
let green = NSColor(srgbRed: 0x21 / 255, green: 0x4C / 255, blue: 0x45 / 255, alpha: 1)
let gold = NSColor(srgbRed: 0xE9 / 255, green: 0xCF / 255, blue: 0x94 / 255, alpha: 1)
let cream = NSColor(srgbRed: 0xF6 / 255, green: 0xE7 / 255, blue: 0xC8 / 255, alpha: 1)
let bezel = NSColor(srgbRed: 0.05, green: 0.12, blue: 0.11, alpha: 1)
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

// MARK: - Drawing helpers (Core Graphics coordinates: origin bottom left)

func makeContext(_ w: Int, _ h: Int, data: UnsafeMutableRawPointer? = nil, bytesPerRow: Int = 0) -> CGContext {
    CGContext(data: data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: sRGB,
              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
}

func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
}

/// Draws text centered (or left-aligned) in a rectangle, wrapping as needed.
func draw(_ text: String, in rect: CGRect, font: NSFont, color: NSColor, context: CGContext,
          alignment: NSTextAlignment = .center) {
    let style = NSMutableParagraphStyle()
    style.alignment = alignment
    style.lineSpacing = font.pointSize * 0.15
    let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    let bounds = string.boundingRect(with: rect.size, options: [.usesLineFragmentOrigin, .usesFontLeading])
    // Vertically centered in the rectangle.
    let y = rect.minY + (rect.height - bounds.height) / 2
    string.draw(with: CGRect(x: rect.minX, y: y, width: rect.width, height: bounds.height),
                options: [.usesLineFragmentOrigin, .usesFontLeading])
    NSGraphicsContext.restoreGraphicsState()
}

func image(_ w: Int, _ h: Int, _ body: (CGContext) -> Void) -> CGImage {
    let context = makeContext(w, h)
    body(context)
    return context.makeImage()!
}

// MARK: - Static layers

let leftX: CGFloat = 140, leftWidth: CGFloat = 940

let background = image(width, height) { c in
    c.setFillColor(green.cgColor)
    c.fill(CGRect(x: 0, y: 0, width: width, height: height))
    // Header: icon, name and Devanagari name.
    c.draw(icon, in: CGRect(x: leftX, y: 860, width: 110, height: 110))
    draw("Swarabhyas", in: CGRect(x: leftX + 140, y: 908, width: 700, height: 70), font: font(56, .semibold),
         color: cream, context: c, alignment: .left)
    draw("स्वराभ्यास · Listen. Repeat. Master.", in: CGRect(x: leftX + 140, y: 856, width: 760, height: 50),
         font: font(30), color: gold, context: c, alignment: .left)
}

func card(_ lines: [(String, NSFont, NSColor, CGFloat)], iconSize: CGFloat) -> CGImage {
    image(width, height) { c in
        c.setFillColor(green.cgColor)
        c.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let total = iconSize + 40 + lines.reduce(0) { $0 + $1.3 }
        var y = (CGFloat(height) + total) / 2 - iconSize
        c.draw(icon, in: CGRect(x: (CGFloat(width) - iconSize) / 2, y: y, width: iconSize, height: iconSize))
        y -= 40
        for (text, f, color, lineHeight) in lines {
            y -= lineHeight
            draw(text, in: CGRect(x: 0, y: y, width: CGFloat(width), height: lineHeight), font: f, color: color, context: c)
        }
    }
}

let titleCard = card([("Swarabhyas", font(120, .bold), cream, 150),
                      ("स्वराभ्यास", font(64), gold, 100),
                      ("Listen. Repeat. Master.", font(46, .medium), cream, 70),
                      ("Melodic practice by ear, for iPhone", font(34), gold, 56)], iconSize: 280)
let endCard = card([("Swarabhyas", font(100, .bold), cream, 130),
                    ("github.com/rao94583/Swarabhyas", font(44, .medium), gold, 70),
                    ("Made for the Roland Aerophone Brisa · Swift · SwiftUI", font(30), cream, 50)], iconSize: 220)

let captionImages: [CGImage] = timeline.captions.map { caption in
    image(Int(leftWidth), 520) { c in
        draw(caption.text, in: CGRect(x: 0, y: 0, width: leftWidth, height: 520), font: font(60, .medium),
             color: cream, context: c, alignment: .left)
    }
}

// MARK: - Source video

let source = AVURLAsset(url: videoURL)
let sourceTrack = try await source.loadTracks(withMediaType: .video)[0]
let reader = try AVAssetReader(asset: source)
let readerOutput = AVAssetReaderTrackOutput(track: sourceTrack, outputSettings: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
])
reader.add(readerOutput)
reader.startReading()
let ciContext = CIContext()
var pendingSample = readerOutput.copyNextSampleBuffer()
let firstTime = pendingSample.map { CMSampleBufferGetPresentationTimeStamp($0).seconds } ?? 0
var screen: CGImage?

/// The screen as it was at time t (the recording has a variable frame rate).
func screenFrame(at t: Double) -> CGImage? {
    while let sample = pendingSample, CMSampleBufferGetPresentationTimeStamp(sample).seconds - firstTime <= t {
        if let pixels = CMSampleBufferGetImageBuffer(sample) {
            let ci = CIImage(cvPixelBuffer: pixels)
            screen = ciContext.createCGImage(ci, from: ci.extent, format: .BGRA8, colorSpace: sRGB)
        }
        pendingSample = readerOutput.copyNextSampleBuffer()
    }
    return screen
}

// MARK: - Frames

func alpha(_ t: Double, from start: Double, to end: Double, fade: Double = 0.35) -> CGFloat {
    guard t >= start - fade, t <= end + fade else { return 0 }
    return CGFloat(min(1, (t - (start - fade)) / fade, ((end + fade) - t) / fade))
}

func render(_ t: Double, into c: CGContext) {
    c.draw(background, in: CGRect(x: 0, y: 0, width: width, height: height))
    if let screen = screenFrame(at: t) {
        let h: CGFloat = 960, w = h * CGFloat(screen.width) / CGFloat(screen.height)
        let rect = CGRect(x: CGFloat(width) - 230 - w, y: (CGFloat(height) - h) / 2, width: w, height: h)
        let radius = w * 0.14
        c.setFillColor(bezel.cgColor)
        c.addPath(CGPath(roundedRect: rect.insetBy(dx: -14, dy: -14), cornerWidth: radius + 14, cornerHeight: radius + 14, transform: nil))
        c.fillPath()
        c.saveGState()
        c.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        c.clip()
        c.interpolationQuality = .high
        c.draw(screen, in: rect)
        c.restoreGState()
    }
    for (caption, picture) in zip(timeline.captions, captionImages) {
        let a = alpha(t, from: caption.start, to: caption.end - 0.35)
        guard a > 0 else { continue }
        c.setAlpha(a)
        c.draw(picture, in: CGRect(x: leftX, y: 260, width: leftWidth, height: 520))
        c.setAlpha(1)
    }
    if t < timeline.titleEnd + 0.8 {
        c.setAlpha(CGFloat(min(1, (timeline.titleEnd + 0.8 - t) / 0.8)))
        c.draw(titleCard, in: CGRect(x: 0, y: 0, width: width, height: height))
        c.setAlpha(1)
    }
    if t > timeline.endStart {
        c.setAlpha(CGFloat(min(1, (t - timeline.endStart) / 0.8)))
        c.draw(endCard, in: CGRect(x: 0, y: 0, width: width, height: height))
        c.setAlpha(1)
    }
}

// MARK: - Writing

let writer = try AVAssetWriter(outputURL: outURL, fileType: .mp4)
let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 10_000_000],
])
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
])
writer.add(videoInput)

let audioAsset = AVURLAsset(url: audioURL)
let audioTrack = try await audioAsset.loadTracks(withMediaType: .audio)[0]
let audioFormat = try await audioTrack.load(.formatDescriptions)[0]
let sampleRate = CMAudioFormatDescriptionGetStreamBasicDescription(audioFormat)!.pointee.mSampleRate
let audioReader = try AVAssetReader(asset: audioAsset)
let audioOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [
    AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
    AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
])
audioReader.add(audioOutput)
audioReader.startReading()
let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
    AVEncoderBitRateKey: 160_000,
])
writer.add(audioInput)

writer.startWriting()
writer.startSession(atSourceTime: .zero)

let totalFrames = Int(timeline.duration * fps)
var frameIndex = 0
let group = DispatchGroup()
group.enter()
videoInput.requestMediaDataWhenReady(on: DispatchQueue(label: "video")) {
    while videoInput.isReadyForMoreMediaData {
        guard frameIndex < totalFrames else {
            videoInput.markAsFinished()
            group.leave()
            return
        }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        CVPixelBufferLockBaseAddress(buffer!, [])
        let context = makeContext(width, height, data: CVPixelBufferGetBaseAddress(buffer!),
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(buffer!))
        render(Double(frameIndex) / fps, into: context)
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(frameIndex), timescale: CMTimeScale(fps)))
        frameIndex += 1
        if frameIndex % 300 == 0 { print("frame \(frameIndex) of \(totalFrames)") }
    }
}
group.enter()
audioInput.requestMediaDataWhenReady(on: DispatchQueue(label: "audio")) {
    while audioInput.isReadyForMoreMediaData {
        guard let sample = audioOutput.copyNextSampleBuffer() else {
            audioInput.markAsFinished()
            group.leave()
            return
        }
        audioInput.append(sample)
    }
}
group.wait()
await writer.finishWriting()
if writer.status != .completed {
    print("Writing failed: \(writer.error?.localizedDescription ?? "unknown error")")
    exit(1)
}
print("Wrote \(outURL.path)")
