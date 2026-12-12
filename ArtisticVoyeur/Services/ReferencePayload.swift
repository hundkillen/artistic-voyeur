import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Builds exactly what a reference sends: a stick figure for pose (never the photo), a head crop for
/// face/hair/expression/makeup, close-ups of drawn boxes, and the covered whole image only when needed.
enum ReferencePayload {
    struct Part: Identifiable, Sendable {
        let id = UUID()
        /// Shown in the preview and sent as the image caption.
        var title: String
        var image: EncodedImage?
        /// Extra text sent with it (pose description, body location).
        var note: String?
        var preview: CGImage?
    }

    /// The parts for one reference, in a stable order.
    static func parts(for reference: ReferenceImage, archive: Data, letter: String) -> [Part] {
        let aspects = reference.aspects
        guard !aspects.isEmpty, let full = covered(archive: archive, strokes: reference.coverStrokes) else { return [] }
        var parts: [Part] = []
        let kinds = Dictionary(grouping: aspects, by: ReferenceAspects.kind(of:))

        if let pose = kinds[.pose], !pose.isEmpty {
            if let p = reference.pose, let fig = ReferenceVision.stickFigure(p, width: reference.pixelWidth, height: reference.pixelHeight),
               let png = ReferenceVision.pngData(fig) {
                parts.append(Part(
                    title: "Reference \(letter): pose (stick figure only)",
                    image: EncodedImage(data: png, mediaType: "image/png"),
                    note: "Pose description: " + poseNote(reference, p),
                    preview: fig
                ))
            } else {
                parts.append(Part(title: "Reference \(letter): pose", image: nil,
                                  note: "No body pose could be detected in reference \(letter), so its pose isn't used.", preview: nil))
            }
        }

        if kinds[.depth] != nil, let scaled = crop(full, CGRect(x: 0, y: 0, width: 1, height: 1), maxSide: 1600),
           let jpeg = jpeg(scaled) {
            let polarity = reference.depthNearIsBright == false
                ? "In this map DARKER means closer (it's inverted: the background is the brightest)."
                : "In this map brighter means closer and darker means farther (the background is darkest)."
            var note = "This is a depth map, not a photo. \(polarity)"
            if let p = reference.pose { note += " On-device pose reading: " + poseNote(reference, p) }
            else if !reference.perspective.isEmpty { note += " Perspective: \(reference.perspective.sentence())" }
            parts.append(Part(title: "Reference \(letter): depth map (pose and 3D shape only)",
                              image: EncodedImage(data: jpeg, mediaType: "image/jpeg"), note: note, preview: scaled))
        }

        // A shaped expression goes as words, so the photo isn't needed for it.
        let shaped = aspects.contains(ReferenceAspects.expression) ? reference.expression : nil
        if let shaped {
            parts.append(Part(
                title: "Reference \(letter): expression, gaze and head position (words only)", image: nil,
                note: """
                Chosen by the user. Put this sentence in every prompt exactly as written, right after the age line and \
                any "Face:" sentence, translated only when the prompt is in another language: "\(shaped.promptSentence)" \
                It replaces every other mention of facial expression, mood of the face, gaze and head position, and goes \
                before what a pose or photo shows of the head. It says nothing about who the person is: facial features, \
                age, hair and makeup stay as they are.
                """,
                preview: nil
            ))
        }

        if let head = kinds[.head]?.filter({ shaped == nil || $0 != ReferenceAspects.expression }), !head.isEmpty {
            let rect = reference.headCrop ?? CGRect(x: 0, y: 0, width: 1, height: 1)
            if let crop = crop(full, rect, maxSide: 1024), let jpeg = jpeg(crop) {
                parts.append(Part(title: "Reference \(letter): \(head.joined(separator: ", ")) (head crop)",
                                  image: EncodedImage(data: jpeg, mediaType: "image/jpeg"), note: nil, preview: crop))
            }
        }

        var wholeAspects = kinds[.whole] ?? []
        if let details = kinds[.detail], !details.isEmpty {
            if reference.detailBoxes.isEmpty {
                wholeAspects += details
            } else {
                for (index, box) in reference.detailBoxes.enumerated() {
                    let padded = box.rect.insetBy(dx: -box.rect.width * 0.08, dy: -box.rect.height * 0.08)
                        .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                    guard let crop = crop(full, padded, maxSide: 768), let jpeg = jpeg(crop) else { continue }
                    let label = box.label.isEmpty ? details.joined(separator: ", ") : box.label
                    let location = ReferenceVision.bodyLocation(of: box.rect, pose: reference.pose)
                    parts.append(Part(
                        title: "Reference \(letter): close-up \(index + 1), \(label)",
                        image: EncodedImage(data: jpeg, mediaType: "image/jpeg"),
                        note: location.map { "Located on the \($0)." },
                        preview: crop
                    ))
                }
            }
        }

        if !wholeAspects.isEmpty, let scaled = crop(full, CGRect(x: 0, y: 0, width: 1, height: 1), maxSide: 1600), let jpeg = jpeg(scaled) {
            parts.append(Part(title: "Reference \(letter): \(wholeAspects.joined(separator: ", "))",
                              image: EncodedImage(data: jpeg, mediaType: "image/jpeg"), note: nil, preview: scaled))
        }

        if !reference.coverStrokes.isEmpty {
            for i in parts.indices where parts[i].image != nil && !parts[i].title.contains("stick figure")
                && !parts[i].title.contains("depth map") {
                parts[i].note = [parts[i].note, "Flat grey areas are intentionally covered; don't guess what's under them."]
                    .compactMap { $0 }.joined(separator: " ")
            }
        }
        return parts
    }

    /// The pose in words plus the perspective, worded so they agree with each other.
    private static func poseNote(_ reference: ReferenceImage, _ pose: PoseData) -> String {
        let aspect = reference.aspectRatio
        let perspective = reference.perspective.sentence(headBelowHips: ReferenceVision.posture(pose.joints, aspect: aspect).headBelowHips)
        // Written fresh, so poses saved by an earlier version get the current wording too.
        return ReferenceVision.describe(pose, aspect: aspect) + (perspective.isEmpty ? "" : " Perspective: " + perspective)
    }

    // MARK: Image helpers

    /// The archive image with cover strokes painted flat grey.
    static func covered(archive: Data, strokes: [CoverStroke]) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(archive as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 4096,
              ] as CFDictionary)
        else { return nil }
        guard !strokes.isEmpty else { return image }
        let w = image.width, h = image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return image }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(gray: 0.5, alpha: 1))
        ctx.setStrokeColor(CGColor(gray: 0.5, alpha: 1))
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for stroke in strokes {
            let radius = stroke.radius * Double(w)
            let points = stroke.points.map { CGPoint(x: $0.x * Double(w), y: (1 - $0.y) * Double(h)) }
            guard let first = points.first else { continue }
            ctx.fillEllipse(in: CGRect(x: first.x - radius, y: first.y - radius, width: radius * 2, height: radius * 2))
            ctx.setLineWidth(radius * 2)
            ctx.move(to: first)
            for p in points.dropFirst() { ctx.addLine(to: p) }
            ctx.strokePath()
        }
        return ctx.makeImage()
    }

    /// Crops a normalized rect (top-left origin) and scales it down to `maxSide`.
    static func crop(_ image: CGImage, _ rect: CGRect, maxSide: Double) -> CGImage? {
        let w = Double(image.width), h = Double(image.height)
        let pixel = CGRect(x: rect.minX * w, y: rect.minY * h, width: rect.width * w, height: rect.height * h).integral
        guard let cropped = image.cropping(to: pixel) else { return nil }
        let scale = min(1, maxSide / Double(max(cropped.width, cropped.height)))
        guard scale < 1 else { return cropped }
        let nw = max(Int(Double(cropped.width) * scale), 1), nh = max(Int(Double(cropped.height) * scale), 1)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return cropped }
        ctx.interpolationQuality = .high
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: nw, height: nh))
        return ctx.makeImage()
    }

    static func jpeg(_ image: CGImage, quality: Double = 0.85) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    static func letter(_ index: Int) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return index < letters.count ? String(letters[index]) : "\(index + 1)"
    }
}
