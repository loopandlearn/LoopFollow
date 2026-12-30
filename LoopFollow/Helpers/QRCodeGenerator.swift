// LoopFollow
// QRCodeGenerator.swift

import CoreImage
import UIKit

enum QRCodeGenerator {
    /// Modules of background on each side of a code.
    private static let quietZone: CGFloat = 4

    /// Generates a QR code image with custom colors
    /// - Parameters:
    ///   - string: The string to encode in the QR code
    ///   - size: The size of the generated image (default: 200x200)
    ///   - foregroundColor: The color of the QR code (default: black)
    ///   - backgroundColor: The background color (default: white)
    ///   - correctionLevel: The error correction level (default: .M)
    /// - Returns: A UIImage containing the QR code, or nil if generation fails
    static func generateQRCode(
        from string: String,
        size: CGSize = CGSize(width: 200, height: 200),
        foregroundColor: UIColor = .black,
        backgroundColor: UIColor = .white,
        correctionLevel: String = "M"
    ) -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else {
            return nil
        }
        filter.setValue(string.data(using: .utf8), forKey: "inputMessage")
        filter.setValue(correctionLevel, forKey: "inputCorrectionLevel")

        guard let outputImage = filter.outputImage else {
            return nil
        }
        let colored = outputImage.applyingFilter("CIFalseColor", parameters: [
            "inputColor0": CIColor(color: foregroundColor),
            "inputColor1": CIColor(color: backgroundColor),
        ])
        guard let code = CIContext().createCGImage(colored, from: colored.extent) else {
            return nil
        }

        // The generator's image is one pixel per module, with one module of background around the code.
        let modules = CGFloat(code.width)
        let format = UIGraphicsImageRendererFormat.default()
        // A module covers a whole number of screen pixels, which keeps its edges sharp.
        let pixels = min(size.width, size.height) * format.scale
        let side = modules * max(1, (pixels / (modules - 2 + 2 * quietZone)).rounded(.down)) / format.scale
        // Centered on a whole pixel
        let x = ((size.width - side) / 2 * format.scale).rounded(.down) / format.scale
        let y = ((size.height - side) / 2 * format.scale).rounded(.down) / format.scale

        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            backgroundColor.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.interpolationQuality = .none
            UIImage(cgImage: code).draw(in: CGRect(x: x, y: y, width: side, height: side))
        }
    }
}
