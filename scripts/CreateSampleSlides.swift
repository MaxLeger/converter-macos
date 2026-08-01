import AppKit
import Foundation

struct SlideDefinition {
    let eyebrow: String
    let title: String
    let bullets: [String]
    let accent: NSColor
}

let slides = [
    SlideDefinition(
        eyebrow: "CONVERTER · STEP 2",
        title: "Local Video Analysis",
        bullets: [
            "Reuse the downloaded media file",
            "Transcribe speech with timestamps",
            "Keep processing private and on this Mac"
        ],
        accent: NSColor(calibratedRed: 0.22, green: 0.48, blue: 0.96, alpha: 1)
    ),
    SlideDefinition(
        eyebrow: "VISUAL TIMELINE",
        title: "Meaningful Changes Only",
        bullets: [
            "Sample one lightweight frame per second",
            "Compare perceptual hash, histogram, and luma",
            "Debounce transitions to ignore animations"
        ],
        accent: NSColor(calibratedRed: 0.38, green: 0.70, blue: 0.42, alpha: 1)
    ),
    SlideDefinition(
        eyebrow: "COMBINED CONTEXT",
        title: "Speech + Slides",
        bullets: [
            "Attempt optional OCR on each representative image",
            "Align each transcript segment by time",
            "Keep the image and transcript authoritative"
        ],
        accent: NSColor(calibratedRed: 0.80, green: 0.43, blue: 0.91, alpha: 1)
    ),
    SlideDefinition(
        eyebrow: "PORTABLE RESULTS",
        title: "Ready to Export",
        bullets: [
            "Complete chronological transcript.json",
            "Aligned timeline in aligned.json",
            "Only referenced slide images, with optional OCR"
        ],
        accent: NSColor(calibratedRed: 0.96, green: 0.56, blue: 0.22, alpha: 1)
    )
]

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("Usage: CreateSampleSlides.swift OUTPUT_DIRECTORY\n".utf8))
    exit(64)
}

let outputDirectory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

let size = NSSize(width: 1280, height: 720)
for (index, slide) in slides.enumerated() {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size.width),
        pixelsHigh: Int(size.height),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw NSError(domain: "ConverterSample", code: 1)
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context

    let canvas = NSRect(origin: .zero, size: size)
    NSColor(calibratedWhite: 0.075, alpha: 1).setFill()
    canvas.fill()

    slide.accent.setFill()
    NSBezierPath(
        roundedRect: NSRect(x: 74, y: 611, width: 236, height: 34),
        xRadius: 17,
        yRadius: 17
    ).fill()

    NSString(string: slide.eyebrow).draw(
        in: NSRect(x: 92, y: 618, width: 205, height: 20),
        withAttributes: [
            .font: NSFont.systemFont(ofSize: 14, weight: .bold),
            .foregroundColor: NSColor.white,
            .kern: 1.2
        ]
    )

    NSString(string: slide.title).draw(
        in: NSRect(x: 74, y: 470, width: 1_080, height: 92),
        withAttributes: [
            .font: NSFont.systemFont(ofSize: 62, weight: .bold),
            .foregroundColor: NSColor.white
        ]
    )

    for (bulletIndex, bullet) in slide.bullets.enumerated() {
        let y = 356 - CGFloat(bulletIndex * 82)
        slide.accent.setFill()
        NSBezierPath(ovalIn: NSRect(x: 82, y: y + 11, width: 14, height: 14)).fill()
        NSString(string: bullet).draw(
            in: NSRect(x: 122, y: y, width: 1_060, height: 46),
            withAttributes: [
                .font: NSFont.systemFont(ofSize: 30, weight: .medium),
                .foregroundColor: NSColor(calibratedWhite: 0.88, alpha: 1)
            ]
        )
    }

    NSString(string: String(format: "%02d / %02d", index + 1, slides.count)).draw(
        in: NSRect(x: 1_090, y: 52, width: 120, height: 24),
        withAttributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 18, weight: .medium),
            .foregroundColor: NSColor(calibratedWhite: 0.58, alpha: 1)
        ]
    )

    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()

    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "ConverterSample", code: 2)
    }
    try png.write(
        to: outputDirectory.appendingPathComponent(String(format: "slide-%02d.png", index + 1)),
        options: .atomic
    )
}
