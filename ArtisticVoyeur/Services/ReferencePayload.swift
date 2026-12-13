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
        let sent = reference.includedPeople
        let several = sent.count > 1
        guard !sent.isEmpty else {
            return [Part(title: "Reference \(letter)", image: nil, note: "No person is picked in reference \(letter), so it isn't used.", preview: nil)]
        }
        let kinds = Dictionary(grouping: aspects, by: ReferenceAspects.kind(of:))

        if let pose = kinds[.pose], !pose.isEmpty {
            let painted = sent.filter { $0.person.usedPainting != nil }
            if !painted.isEmpty, let picture = paintedPicture(reference, painted), let png = ReferenceVision.pngData(picture) {
                parts.append(Part(
                    title: painted.count > 1
                        ? "Reference \(letter): painted poses of \(painted.count) people (colors only)"
                        : "Reference \(letter): painted pose (colors only)",
                    image: EncodedImage(data: png, mediaType: "image/png"),
                    note: paintedNote(reference, painted), preview: picture
                ))
            }
            let figures = sent.filter { $0.person.usedPainting == nil && $0.person.pose != nil }
            if !figures.isEmpty, let fig = figure(reference, figures), let png = ReferenceVision.pngData(fig) {
                parts.append(Part(
                    title: figures.count > 1
                        ? "Reference \(letter): poses of \(figures.count) people (stick figures only)"
                        : "Reference \(letter): pose\(painted.isEmpty ? "" : " of \(heading(reference, figures[0]))") (stick figure only)",
                    image: EncodedImage(data: png, mediaType: "image/png"),
                    note: (figures.count > 1 ? "" : "Pose description: ") + peopleNote(reference, figures)
                        + (painted.isEmpty ? "" : " The painted people in the other picture are in the same frame, at the same scale."),
                    preview: fig
                ))
            } else if painted.isEmpty {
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
            // A painted pose that goes along says it better than what the app reads.
            let figures = sent.filter { $0.person.pose != nil && (kinds[.pose] == nil || $0.person.usedPainting == nil) }
            if !figures.isEmpty { note += " On-device pose reading: " + peopleNote(reference, figures) }
            else if !reference.perspective.isEmpty { note += " Perspective: \(reference.perspective.sentence())" }
            parts.append(Part(title: "Reference \(letter): depth map (pose and 3D shape only)",
                              image: EncodedImage(data: jpeg, mediaType: "image/jpeg"), note: note, preview: scaled))
        }

        // A shaped expression goes as words, so the photo isn't needed for it.
        let wantsExpression = aspects.contains(ReferenceAspects.expression)
        let shaped = wantsExpression ? sent.compactMap { item in item.person.expression.map { (item, $0) } } : []
        if let only = shaped.first, !several {
            parts.append(Part(
                title: "Reference \(letter): expression, gaze and head position (words only)", image: nil,
                note: whose(reference, only.0.person) + """
                Chosen by the user. Put this sentence in every prompt exactly as written, right after the age line and \
                any "Face:" sentence, translated only when the prompt is in another language: "\(only.1.promptSentence)" \
                \(expressionScope)
                """,
                preview: nil
            ))
        } else if !shaped.isEmpty {
            let lines = shaped.map { item, face in
                "\(heading(reference, item)): \"\(face.promptSentence(of: "<who this is in the prompt>"))\""
            }
            parts.append(Part(
                title: "Reference \(letter): expressions, gaze and head positions (words only)", image: nil,
                note: """
                Chosen by the user. Put one sentence per person in every prompt, right after the age line and any "Face:" \
                sentence, exactly as written (translated only when the prompt is in another language); replace only the \
                part in angle brackets with a few words for that person: \(lines.joined(separator: " ")) \(labelRule) \
                Left and right with "their" are the person's own. \(expressionScope)
                """,
                preview: nil
            ))
        }

        if let head = kinds[.head], !head.isEmpty {
            for item in sent {
                let wanted = head.filter { !(wantsExpression && item.person.expression != nil) || $0 != ReferenceAspects.expression }
                let rect = item.person.headCrop ?? CGRect(x: 0, y: 0, width: 1, height: 1)
                guard !wanted.isEmpty, let crop = crop(full, rect, maxSide: 1024), let jpeg = jpeg(crop) else { continue }
                let who = several ? ", \(heading(reference, item))" : ""
                parts.append(Part(title: "Reference \(letter): \(wanted.joined(separator: ", ")) (head crop)\(who)",
                                  image: EncodedImage(data: jpeg, mediaType: "image/jpeg"),
                                  note: several ? "The head crop of Person \(item.letter) goes to that person only. \(labelRule)" : nil, preview: crop))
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
                    let location = boxLocation(box.rect, in: reference)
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
            for i in parts.indices where parts[i].image != nil && !parts[i].title.contains("stick figure") && !parts[i].title.contains("painted pose")
                && !parts[i].title.contains("depth map") {
                parts[i].note = [parts[i].note, "Flat grey areas are intentionally covered; don't guess what's under them."]
                    .compactMap { $0 }.joined(separator: " ")
            }
        }
        return parts
    }

    // MARK: People

    private typealias Sent = (letter: String, index: Int, person: FigurePerson)

    private static let expressionScope = """
    It replaces every other mention of facial expression, mood of the face, gaze and head position, and goes \
    before what a pose or photo shows of the head. It says nothing about who the person is: facial features, \
    age, hair and makeup stay as they are.
    """

    private static let labelRule = """
    The letters are only labels in these notes: never write "Person A" or a letter in a prompt, name each one the way \
    the prompt does.
    """

    /// Who one picked person is when others in the image were left out.
    private static func whose(_ reference: ReferenceImage, _ person: FigurePerson) -> String {
        let role = person.role.trimmingCharacters(in: .whitespacesAndNewlines)
        return role.isEmpty ? "" : "This is only for \(role) in the prompt. "
    }

    /// "Person A (left in the frame; in the prompt: the woman in red)".
    private static func heading(_ reference: ReferenceImage, _ item: Sent) -> String {
        let role = item.person.role.trimmingCharacters(in: .whitespacesAndNewlines)
        let about = [reference.place(of: item.person.id), role.isEmpty ? nil : "in the prompt: \(role)"].compactMap { $0 }
        return "Person \(item.letter)" + (about.isEmpty ? "" : " (\(about.joined(separator: "; ")))")
    }

    /// The figures in one picture: one plain figure, or several in their own colours with letters.
    private static func figure(_ reference: ReferenceImage, _ people: [Sent]) -> CGImage? {
        // The one in front is drawn last.
        let ordered = people.filter { $0.person.id != reference.frontPerson } + people.filter { $0.person.id == reference.frontPerson }
        let several = people.count > 1
        return ReferenceVision.stickFigures(
            ordered.compactMap { item in item.person.pose.map { ($0, several ? item.index : nil, several ? item.letter : nil) } },
            width: reference.pixelWidth, height: reference.pixelHeight)
    }

    private static func paintedPicture(_ reference: ReferenceImage, _ people: [Sent]) -> CGImage? {
        let ordered = people.filter { $0.person.id != reference.frontPerson } + people.filter { $0.person.id == reference.frontPerson }
        let labelled = reference.includedPeople.count > 1
        return PosePainter.picture(ordered.compactMap { item in item.person.usedPainting.map { ($0, labelled ? item.letter : nil) } },
                                   width: reference.pixelWidth, height: reference.pixelHeight)
    }

    /// The colour key, then per person what can't be seen, the corrected reading and what the user chose elsewhere.
    static func paintedNote(_ reference: ReferenceImage, _ people: [(letter: String, index: Int, person: FigurePerson)]) -> String {
        let seen = people.map { item in
            item.person.usedPainting.map { PosePainter.visibleParts($0, width: reference.pixelWidth, height: reference.pixelHeight) } ?? []
        }
        let several = reference.includedPeople.count > 1
        var lines = [PosePainter.key(for: seen.reduce(into: []) { $0.formUnion($1) })]
        if several {
            lines.append("""
            Everyone uses the same colors; the letter on the head says who is who. \(labelRule) Match each one to a person in \
            the prompt by what "in the prompt" says, otherwise by where they are in the frame. Give everyone their own pose, \
            never swap or merge them, and make clear whose left or right you mean.
            """)
        }
        func low(_ person: FigurePerson) -> Bool {
            guard let head = person.painting?.center(of: .head), let hips = person.painting?.center(of: .hips) else { return false }
            return head.y > hips.y
        }
        let shared = [reference.perspective.cameraSentence(headBelowHips: people.allSatisfy { low($0.person) }), reference.perspective.framingSentence]
            .filter { !$0.isEmpty }.joined(separator: " ")
        if !shared.isEmpty { lines.append(shared) }
        for (item, visible) in zip(people, seen) {
            guard let painting = item.person.usedPainting else { continue }
            let hands = reference.hands(of: item.person)
            let body = item.person.perspective.bodySentence(headBelowHips: low(item.person))
            var text: [String] = []
            if let reading = painting.currentReading {
                text.append("The pose in words, checked by the user; follow it where the painting is unclear: \(reading)")
            }
            text += ["left", "right"].compactMap { side in
                hands[side].map { ReferenceVision.handSentence(side, on: $0, joints: item.person.pose?.joints ?? [:], aspect: reference.aspectRatio) }
            }
            text += [PosePainter.hiddenNote(painting, visible: visible), body].filter { !$0.isEmpty }
            let all = text.joined(separator: " ")
            if several { lines.append(heading(reference, item) + ": " + named(all, "Person \(item.letter)")) }
            else { lines.append(whose(reference, item.person) + all) }
        }
        if several, let front = people.first(where: { $0.person.id == reference.frontPerson }) {
            lines.append("Person \(front.letter) is in front, nearest the camera.")
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// The poses in words. Written fresh, so poses saved by an earlier version get the current wording too.
    private static func peopleNote(_ reference: ReferenceImage, _ people: [Sent]) -> String {
        guard people.count > 1 else {
            guard let item = people.first, let pose = item.person.pose else { return "" }
            return whose(reference, item.person) + poseNote(reference, item.person, pose)
        }
        let aspect = reference.aspectRatio
        let lows = people.map { item in item.person.pose.map { ReferenceVision.posture($0.joints, aspect: aspect).headBelowHips } ?? false }
        var lines = ["""
        \(people.count) people, each in one color with a letter over the head. \(labelRule) Match each one to a person in \
        the prompt by what "in the prompt" says, otherwise by where they are in the frame and what they do. Give everyone \
        their own pose, never swap or merge them, and keep the distance, overlap and touch between them as in the picture. \
        When you name someone's own left or right, make clear whose it is.
        """]
        let shared = [reference.perspective.cameraSentence(headBelowHips: lows.allSatisfy { $0 }), reference.perspective.framingSentence]
            .filter { !$0.isEmpty }.joined(separator: " ")
        if !shared.isEmpty { lines.append("For the whole picture: " + shared.replacingOccurrences(of: "the subject's lowered eyes", with: "their lowered eyes").replacingOccurrences(of: "the subject", with: "them")) }
        for (item, low) in zip(people, lows) {
            guard let pose = item.person.pose else { continue }
            let body = item.person.perspective.bodySentence(headBelowHips: low)
            let text = ReferenceVision.describe(pose.joints, aspect: aspect, hands: reference.hands(of: item.person))
                + (body.isEmpty ? "" : " " + body)
            lines.append(heading(reference, item) + ": " + named(text, "Person \(item.letter)"))
        }
        if let front = people.first(where: { $0.person.id == reference.frontPerson }) {
            lines.append("Person \(front.letter) is in front, nearest the camera.")
        }
        return lines.joined(separator: "\n")
    }

    /// The same sentences about a named person instead of "the subject".
    static func named(_ text: String, _ name: String) -> String {
        text.replacingOccurrences(of: "The subject", with: name).replacingOccurrences(of: "the subject", with: name)
    }

    /// One pose in words plus the perspective, worded so they agree with each other.
    private static func poseNote(_ reference: ReferenceImage, _ person: FigurePerson, _ pose: PoseData) -> String {
        let aspect = reference.aspectRatio
        let perspective = person.perspective.sentence(headBelowHips: ReferenceVision.posture(pose.joints, aspect: aspect).headBelowHips)
        return ReferenceVision.describe(pose.joints, aspect: aspect, hands: reference.hands(of: person))
            + (perspective.isEmpty ? "" : " Perspective: " + perspective)
    }

    /// Where on the body a box sits; with several people, on whose.
    static func boxLocation(_ rect: CGRect, in reference: ReferenceImage) -> String? {
        let sent = reference.includedPeople
        guard sent.count > 1 else { return ReferenceVision.bodyLocation(of: rect, pose: sent.first?.person.pose) }
        let at = CGPoint(x: rect.midX, y: rect.midY)
        func distance(_ pose: PoseData) -> Double {
            pose.joints.values.map { hypot(($0.x - at.x) * reference.aspectRatio, $0.y - at.y) }.min() ?? .infinity
        }
        let near = sent.filter { $0.person.pose != nil }.min { distance($0.person.pose!) < distance($1.person.pose!) }
        guard let near, let place = ReferenceVision.bodyLocation(of: rect, pose: near.person.pose) else { return nil }
        return "\(place) of \(heading(reference, near))"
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
