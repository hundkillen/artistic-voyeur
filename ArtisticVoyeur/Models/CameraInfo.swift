import Foundation
import ImageIO

/// Camera facts read on-device from a photo's EXIF data (nothing is sent anywhere but the analysis text).
struct CameraInfo: Hashable, Sendable {
    var make: String?
    var model: String?
    var lens: String?
    /// Real focal length in mm.
    var focalLength: Double?
    /// 35 mm-equivalent focal length in mm, when the file has it.
    var focalLength35: Int?
    var aperture: Double?
    /// Seconds.
    var exposure: Double?
    var iso: Int?

    /// Reads EXIF/TIFF properties; nil when the file has no camera data.
    init?(properties props: [CFString: Any]) {
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        func text(_ value: Any?) -> String? {
            guard let s = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)),
                  !s.isEmpty else { return nil }
            return s
        }
        func number(_ value: Any?) -> Double? {
            guard let n = (value as? NSNumber)?.doubleValue, n.isFinite, n > 0 else { return nil }
            return n
        }
        make = text(tiff[kCGImagePropertyTIFFMake])
        model = text(tiff[kCGImagePropertyTIFFModel])
        lens = text(exif[kCGImagePropertyExifLensModel])
        focalLength = number(exif[kCGImagePropertyExifFocalLength])
        focalLength35 = number(exif[kCGImagePropertyExifFocalLenIn35mmFilm]).map { Int($0.rounded()) }
        aperture = number(exif[kCGImagePropertyExifFNumber])
        exposure = number(exif[kCGImagePropertyExifExposureTime])
        iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first?.intValue
            ?? number(exif[kCGImagePropertyExifISOSpeed]).map { Int($0) }
        if iso == 0 { iso = nil }
        // Only camera settings count; a make/model alone (e.g. from an editor) isn't worth showing.
        guard focalLength != nil || aperture != nil || iso != nil || exposure != nil || lens != nil else { return nil }
    }

    /// "Sony ILCE-7M4", without the make repeated when the model already starts with it.
    var camera: String? {
        guard let model else { return make }
        guard let make, let brand = make.split(separator: " ").first?.lowercased(),
              !model.lowercased().contains(brand) else { return model }
        return "\(make.capitalized) \(model)"
    }

    var focalText: String? {
        guard let focalLength else { return focalLength35.map { "\($0) mm (35 mm eq.)" } }
        let real = focalLength.rounded() == focalLength ? "\(Int(focalLength)) mm" : String(format: "%.1f mm", focalLength)
        if let eq = focalLength35, abs(Double(eq) - focalLength) >= 2 { return "\(real) (\(eq) mm eq.)" }
        return real
    }

    var apertureText: String? { aperture.map { $0 >= 10 ? String(format: "f/%.0f", $0) : String(format: "f/%.1f", $0).replacingOccurrences(of: ".0", with: "") } }

    var exposureText: String? {
        guard let exposure else { return nil }
        if exposure >= 1 { return exposure.rounded() == exposure ? "\(Int(exposure)) s" : String(format: "%.1f s", exposure) }
        return "1/\(Int((1 / exposure).rounded())) s"
    }

    var isoText: String? { iso.map { "ISO \($0)" } }

    /// Short line for the chip: "85 mm · f/1.8 · 1/200 s · ISO 100".
    var settingsLine: String {
        [focalText, apertureText, exposureText, isoText].compactMap { $0 }.joined(separator: " · ")
    }

    /// Every known value, one per line (chip tooltip).
    var details: String {
        [camera.map { "Camera: \($0)" }, lens.map { "Lens: \($0)" }, focalText.map { "Focal length: \($0)" },
         apertureText.map { "Aperture: \($0)" }, exposureText.map { "Shutter: \($0)" }, isoText]
            .compactMap { $0 }.joined(separator: "\n")
    }

    /// Facts for the analysis instructions.
    var analysisNote: String {
        let facts = [camera.map { "camera \($0)" }, lens.map { "lens \($0)" }, focalText.map { "focal length \($0)" },
                     apertureText.map { "aperture \($0)" }, exposureText.map { "shutter \($0)" }, isoText]
            .compactMap { $0 }.joined(separator: ", ")
        return """


        CAMERA DATA (read from the photo's EXIF, so these are facts): \(facts). Use them for the camera, lens, \
        depth of field and exposure description instead of estimating, unless the image clearly contradicts them \
        (for example it was heavily cropped or edited). Describe the look they produce (perspective, background blur, \
        motion, grain) in the prompt; don't just list numbers.
        """
    }
}
