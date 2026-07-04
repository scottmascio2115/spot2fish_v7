import UIKit

extension UIImage {
    /// Returns the image scaled so its longest side is at most `maxDimension`
    /// (aspect preserved, scale 1). Images already within bounds are returned
    /// unchanged. Used by the photo-picker bridge to keep upload payloads
    /// around a megabyte.
    func downscaled(to maxDimension: CGFloat) -> UIImage {
        let largestSide = max(size.width, size.height)
        guard largestSide > maxDimension else { return self }

        let scale = maxDimension / largestSide
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
