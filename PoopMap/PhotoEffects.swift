import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Ways to hide what's actually in the photo before it's shared.
enum PhotoStyle: String, CaseIterable, Identifiable {
    case original = "Original"
    case pixel = "Pixel"
    case blur = "Blur"
    case cartoon = "Cartoon"

    var id: String { rawValue }

    var emoji: String {
        switch self {
        case .original: "📷"
        case .pixel: "👾"
        case .blur: "🌫️"
        case .cartoon: "🎨"
        }
    }

    /// Whether the strength slider applies.
    var hasStrength: Bool { self == .pixel || self == .blur }
}

enum PhotoEffects {
    private static let context = CIContext()

    /// Applies a style. `strength` goes from 0 (light) to 1 (heavy).
    /// The original photo is never uploaded when a style is on.
    static func apply(_ style: PhotoStyle, strength: Double = 0.5, to image: UIImage) -> UIImage {
        guard style != .original, let input = CIImage(image: image) else { return image }
        let extent = input.extent
        let longest = max(extent.width, extent.height)
        let strength = min(max(strength, 0), 1)

        let output: CIImage?
        switch style {
        case .original:
            output = input

        case .pixel:
            // Real colors, just chunky. Light = ~80 blocks across, heavy = ~16.
            let blocksAcross = 80 - 64 * strength
            let pixellate = CIFilter.pixellate()
            pixellate.inputImage = input.clampedToExtent()
            pixellate.scale = Float(longest / blocksAcross)
            pixellate.center = CGPoint(x: extent.minX, y: extent.minY)
            output = pixellate.outputImage

        case .blur:
            // Clamp first so the edges don't fade to transparent.
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = input.clampedToExtent()
            blur.radius = Float(longest * (0.01 + 0.05 * strength))
            output = blur.outputImage

        case .cartoon:
            // Smooth out detail, then comic-book ink lines over the real colors.
            let pixellate = CIFilter.pixellate()
            pixellate.inputImage = input.clampedToExtent()
            pixellate.scale = Float(longest / 90)
            pixellate.center = CGPoint(x: extent.minX, y: extent.minY)

            let smooth = CIFilter.gaussianBlur()
            smooth.inputImage = pixellate.outputImage
            smooth.radius = Float(longest / 300)

            let edges = CIFilter.lineOverlay()
            edges.inputImage = smooth.outputImage

            let vivid = CIFilter.colorControls()
            vivid.inputImage = smooth.outputImage
            vivid.saturation = 1.4

            let combine = CIFilter.sourceOverCompositing()
            combine.inputImage = edges.outputImage
            combine.backgroundImage = vivid.outputImage
            output = combine.outputImage
        }

        guard let output,
              let cg = context.createCGImage(output.cropped(to: extent), from: extent) else {
            return image
        }
        return UIImage(cgImage: cg)
    }
}

extension UIImage {
    /// Mirror left-to-right, for fixing a flipped photo.
    func flippedHorizontally() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            ctx.cgContext.translateBy(x: size.width, y: 0)
            ctx.cgContext.scaleBy(x: -1, y: 1)
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
