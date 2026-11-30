import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Ways to hide what's actually in the photo before it's shared.
enum PhotoStyle: String, CaseIterable, Identifiable {
    case original = "Original"
    case pixel = "8-bit"
    case cartoon = "Cartoon"

    var id: String { rawValue }

    var emoji: String {
        switch self {
        case .original: "📷"
        case .pixel: "👾"
        case .cartoon: "🎨"
        }
    }
}

enum PhotoEffects {
    private static let context = CIContext()

    /// Applies a style. The original photo is never uploaded when a style is on.
    static func apply(_ style: PhotoStyle, to image: UIImage) -> UIImage {
        guard style != .original, let input = CIImage(image: image) else { return image }
        let extent = input.extent
        let longest = max(extent.width, extent.height)

        let output: CIImage?
        switch style {
        case .original:
            output = input

        case .pixel:
            // Fewer colors + big chunky blocks: reads as a retro game sprite.
            let posterize = CIFilter.colorPosterize()
            posterize.inputImage = input
            posterize.levels = 5

            let pixellate = CIFilter.pixellate()
            pixellate.inputImage = posterize.outputImage
            pixellate.scale = Float(longest / 24)
            pixellate.center = CGPoint(x: extent.midX, y: extent.midY)
            output = pixellate.outputImage

        case .cartoon:
            // Soft pixel blocks, then comic-book ink and halftone on top.
            let pixellate = CIFilter.pixellate()
            pixellate.inputImage = input
            pixellate.scale = Float(longest / 60)
            pixellate.center = CGPoint(x: extent.midX, y: extent.midY)

            let posterize = CIFilter.colorPosterize()
            posterize.inputImage = pixellate.outputImage
            posterize.levels = 4

            let comic = CIFilter.comicEffect()
            comic.inputImage = posterize.outputImage
            output = comic.outputImage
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
