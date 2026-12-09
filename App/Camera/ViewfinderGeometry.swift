import CoreGraphics

struct ViewfinderGeometry {
    let size: CGSize
    var target: CGRect {
        let side = min(size.width * 0.85, size.height * 0.76)
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
    }

    // Preview and video output share the same portrait orientation and aspect-fill gravity.
    func imageRects(in image: CGSize) -> (visible: CGRect, target: CGRect) {
        let scale = max(size.width / image.width, size.height / image.height)
        let visible = CGRect(x: (image.width - size.width / scale) / 2,
                             y: (image.height - size.height / scale) / 2,
                             width: size.width / scale, height: size.height / scale)
        let crop = CGRect(x: visible.minX + target.minX / scale, y: visible.minY + target.minY / scale,
                          width: target.width / scale, height: target.height / scale)
        return (visible.integral, crop.integral)
    }
}
