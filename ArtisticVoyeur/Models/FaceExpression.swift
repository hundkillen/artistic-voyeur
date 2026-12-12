import Foundation

/// A facial expression, gaze and head position the user shaped in the Face tab. 0 is relaxed everywhere.
/// Left and right brows, eyes and mouth corners are the subject's own; gaze and head use the frame's sides.
/// It never says anything about who the person is (that's the Face Code).
struct FaceExpression: Codable, Hashable, Sendable {
    /// −1 lowered … 1 raised.
    var browLeft = 0.0, browRight = 0.0
    /// 0 … 1: brows drawn together.
    var frown = 0.0
    /// −1 closed … 0 open as usual … 1 wide.
    var eyeLeft = 0.0, eyeRight = 0.0
    /// −1 corner down … 1 corner up.
    var mouthLeft = 0.0, mouthRight = 0.0
    /// 0 closed … 1 wide open.
    var mouthOpen = 0.0
    /// −1 pressed together … 1 pushed forward.
    var lips = 0.0
    /// −1 toward the frame's left / down … 1 right / up. 0, 0 = into the camera.
    var gazeX = 0.0, gazeY = 0.0
    /// −1 toward the frame's left … 1 right.
    var headTilt = 0.0, headTurn = 0.0
    /// −1 chin down … 1 chin up.
    var headNod = 0.0
    /// A word or two for the feeling ("quietly confident"). Optional.
    var mood = ""

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value(_ key: CodingKeys) -> Double { ((try? c.decodeIfPresent(Double.self, forKey: key)) ?? nil) ?? 0 }
        browLeft = value(.browLeft); browRight = value(.browRight); frown = value(.frown)
        eyeLeft = value(.eyeLeft); eyeRight = value(.eyeRight)
        mouthLeft = value(.mouthLeft); mouthRight = value(.mouthRight); mouthOpen = value(.mouthOpen); lips = value(.lips)
        gazeX = value(.gazeX); gazeY = value(.gazeY)
        headTilt = value(.headTilt); headTurn = value(.headTurn); headNod = value(.headNod)
        mood = (try? c.decodeIfPresent(String.self, forKey: .mood)) ?? ""
    }

    /// Both eyes shut: there's no gaze then.
    var eyesClosed: Bool { eyeLeft < -0.85 && eyeRight < -0.85 }

    // MARK: Words

    /// The expression in fixed phrases: the same settings always give the same words.
    var sentence: String {
        var parts: [String] = []
        let feeling = mood.trimmingCharacters(in: CharacterSet(charactersIn: " .,\n"))
        if !feeling.isEmpty { parts.append("\(feeling) expression") }
        let face = [browWords, frownWords, eyeWords, mouthWords].compactMap { $0 }
        let moving = browWords != nil || frownWords != nil || eyeWords != nil || smileWords != nil || mouthOpen > 0.1 || abs(lips) > 0.3
        if !moving, feeling.isEmpty { parts.append("relaxed neutral expression") }
        parts += face
        if let gazeWords { parts.append(gazeWords) }
        parts += headWords
        return parts.joined(separator: ", ")
    }

    static let lead = "Expression: "
    /// The sentence as it stands in prompts.
    var promptSentence: String {
        Self.lead + sentence.components(separatedBy: CharacterSet(charactersIn: ".\n")).joined(separator: ",") + "."
    }

    static let leadOf = "Expression of "
    /// For one of several people: "Expression of the man: …", with their own left and right.
    func promptSentence(of who: String) -> String {
        Self.leadOf + who + ": " + promptSentence.dropFirst(Self.lead.count).replacingOccurrences(of: "the subject's", with: "their")
    }

    private func side(_ left: Bool) -> String { left ? "the subject's left" : "the subject's right" }

    private var browWords: String? {
        func level(_ v: Double) -> Int { v > 0.6 ? 2 : v > 0.2 ? 1 : v < -0.6 ? -2 : v < -0.2 ? -1 : 0 }
        let l = level(browLeft), r = level(browRight)
        // Raised and drawn together reads as worry or sadness, not surprise.
        if frown > 0.2, l > 0, r > 0 { return "inner ends of the eyebrows drawn up" }
        if abs(browLeft - browRight) > 0.3, l != r {
            let leftHigher = browLeft > browRight
            let high = max(l, r)
            if high > 0 { return "\(side(leftHigher)) eyebrow \(high == 2 ? "raised high" : "slightly raised"), the other one \(min(l, r) < 0 ? "lowered" : "relaxed")" }
            return "\(side(!leftHigher)) eyebrow lowered"
        }
        switch level((browLeft + browRight) / 2) {
        case 2: return "eyebrows raised high"
        case 1: return "eyebrows slightly raised"
        case -2: return "eyebrows pulled low over the eyes"
        case -1: return "eyebrows slightly lowered"
        default: return nil
        }
    }

    private var frownWords: String? {
        frown > 0.6 ? "brow deeply furrowed" : frown > 0.2 ? "slight crease between the eyebrows" : nil
    }

    private var eyeWords: String? {
        if eyesClosed { return "eyes closed" }
        if eyeLeft < -0.85 || eyeRight < -0.85 { return "\(side(eyeLeft < eyeRight)) eye closed in a wink" }
        let v = (eyeLeft + eyeRight) / 2
        if v > 0.6 { return "eyes wide open" }
        if v > 0.2 { return "eyes slightly widened" }
        if v < -0.5 { return "heavy-lidded, half-closed eyes" }
        if v < -0.2 { return "eyes slightly narrowed" }
        return nil
    }

    private var smileWords: String? {
        let both = (mouthLeft + mouthRight) / 2
        if abs(mouthLeft - mouthRight) > 0.3 {
            let leftHigher = mouthLeft > mouthRight
            let high = max(mouthLeft, mouthRight)
            if high > 0.1 {
                return "\(high > 0.6 ? "clear" : "faint") one-sided smile with \(side(leftHigher)) corner of the mouth raised"
            }
            return "\(side(!leftHigher)) corner of the mouth pulled down"
        }
        if both > 0.6 { return "broad smile" }
        if both > 0.3 { return "gentle smile" }
        if both > 0.1 { return "faint smile" }
        if both < -0.6 { return "corners of the mouth pulled far down" }
        if both < -0.3 { return "corners of the mouth turned down" }
        if both < -0.1 { return "corners of the mouth slightly turned down" }
        return nil
    }

    private var mouthWords: String? {
        let smiling = (mouthLeft + mouthRight) / 2 > 0.3
        if smiling, mouthOpen > 0.45, (mouthLeft + mouthRight) / 2 > 0.6 { return "laughing with the mouth open, teeth showing" }
        var parts = [smileWords].compactMap { $0 }
        if mouthOpen > 0.7 { parts.append("mouth wide open") }
        else if mouthOpen > 0.35 { parts.append("mouth open") }
        else if mouthOpen > 0.1 { parts.append(smiling ? "lips parted, teeth showing" : "lips parted") }
        else if lips < -0.3 { parts.append("lips pressed together") }
        else { parts.append("lips closed") }
        if lips > 0.3 { parts.append("lips pushed slightly forward") }
        return parts.joined(separator: ", ")
    }

    private var gazeWords: String? {
        guard !eyesClosed else { return nil }
        let far = max(abs(gazeX), abs(gazeY)) > 0.6
        var ways: [String] = []
        if gazeX < -0.2 { ways.append("to the left of the frame") } else if gazeX > 0.2 { ways.append("to the right of the frame") }
        if gazeY < -0.2 { ways.append("down") } else if gazeY > 0.2 { ways.append("up") }
        if ways.isEmpty { return "looking straight into the camera" }
        return "looking \(far ? "far " : "")\(ways.reversed().joined(separator: " and ")), not at the camera"
    }

    private var headWords: [String] {
        var parts: [String] = []
        let way = headTurn < 0 ? "left" : "right"
        switch abs(headTurn) {
        case 0.75...: parts.append("head turned in profile toward the \(way) of the frame")
        case 0.45...: parts.append("head turned three-quarters toward the \(way) of the frame")
        case 0.15...: parts.append("head turned slightly toward the \(way) of the frame")
        default: break
        }
        if abs(headTilt) > 0.15 {
            parts.append("head tilted \(abs(headTilt) > 0.6 ? "clearly" : "slightly") toward the \(headTilt < 0 ? "left" : "right") of the frame")
        }
        if headNod > 0.2 { parts.append(headNod > 0.6 ? "chin lifted high" : "chin slightly lifted") }
        if headNod < -0.2 { parts.append(headNod < -0.6 ? "chin lowered far down" : "chin slightly lowered") }
        return parts
    }

    // MARK: Starting points

    static func make(_ change: (inout FaceExpression) -> Void) -> FaceExpression {
        var face = FaceExpression()
        change(&face)
        return face
    }

    static let starters: [ExpressionPreset] = [
        .init(name: "Neutral", face: FaceExpression()),
        .init(name: "Smile", face: make { $0.mood = "warm"; $0.mouthLeft = 0.5; $0.mouthRight = 0.5; $0.eyeLeft = -0.1; $0.eyeRight = -0.1 }),
        .init(name: "Laugh", face: make { $0.mood = "joyful"; $0.mouthLeft = 0.9; $0.mouthRight = 0.9; $0.mouthOpen = 0.6; $0.eyeLeft = -0.4; $0.eyeRight = -0.4; $0.browLeft = 0.3; $0.browRight = 0.3 }),
        .init(name: "Confident", face: make { $0.mood = "confident"; $0.mouthLeft = 0.45; $0.mouthRight = 0.05; $0.browLeft = 0.45; $0.eyeLeft = -0.25; $0.eyeRight = -0.25; $0.headNod = 0.3 }),
        .init(name: "Bored", face: make { $0.mood = "bored"; $0.eyeLeft = -0.6; $0.eyeRight = -0.6; $0.mouthLeft = -0.2; $0.mouthRight = -0.2; $0.gazeX = 0.5; $0.headTilt = 0.35 }),
        .init(name: "Surprised", face: make { $0.mood = "surprised"; $0.browLeft = 0.9; $0.browRight = 0.9; $0.eyeLeft = 0.9; $0.eyeRight = 0.9; $0.mouthOpen = 0.5 }),
        .init(name: "Angry", face: make { $0.mood = "angry"; $0.browLeft = -0.8; $0.browRight = -0.8; $0.frown = 0.9; $0.eyeLeft = -0.25; $0.eyeRight = -0.25; $0.mouthLeft = -0.4; $0.mouthRight = -0.4; $0.lips = -0.6 }),
        .init(name: "Sad", face: make { $0.mood = "sad"; $0.browLeft = 0.4; $0.browRight = 0.4; $0.frown = 0.5; $0.eyeLeft = -0.3; $0.eyeRight = -0.3; $0.mouthLeft = -0.5; $0.mouthRight = -0.5; $0.gazeY = -0.5; $0.headNod = -0.3 }),
        .init(name: "Tired", face: make { $0.mood = "tired"; $0.eyeLeft = -0.65; $0.eyeRight = -0.65; $0.browLeft = -0.1; $0.browRight = -0.1; $0.mouthOpen = 0.15; $0.headTilt = -0.3; $0.headNod = -0.25 }),
    ]
}

/// A named expression: built in, or saved by the user.
struct ExpressionPreset: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var face: FaceExpression
}

// MARK: The drawn face

/// Something to grab on the drawn face.
enum FaceHandle: String, CaseIterable, Sendable {
    case browLeft, browRight, lidLeft, lidRight, pupilLeft, pupilRight, mouthLeft, mouthRight, lowerLip, nose, crown

    var title: String {
        switch self {
        case .browLeft: "Left eyebrow"
        case .browRight: "Right eyebrow"
        case .lidLeft: "Left eyelid"
        case .lidRight: "Right eyelid"
        case .pupilLeft, .pupilRight: "Gaze"
        case .mouthLeft: "Left corner of the mouth"
        case .mouthRight: "Right corner of the mouth"
        case .lowerLip: "Open mouth"
        case .nose: "Turn head"
        case .crown: "Tilt head"
        }
    }
}

/// Where things are on the drawn face: units of half a face width, y down, origin in the face's middle. The face
/// looks at you, so the subject's left is on the right.
struct FaceLayout {
    var face: FaceExpression

    static let maxTilt = 25.0 * Double.pi / 180
    static let browTravel = 0.17, cornerTravel = 0.17, openTravel = 0.36
    static let gazeTravel = CGSize(width: 0.11, height: 0.06)
    static let headTravel = CGSize(width: 0.34, height: 0.16)

    /// Half the height of an eye's opening.
    static func opening(_ v: Double) -> Double { v < 0 ? 0.115 * (1 + v) : 0.115 + 0.075 * v }

    /// Turn and nod slide the features over the head; nothing is rotated yet.
    func slid(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * (1 - 0.22 * abs(face.headTurn)) + face.headTurn * Self.headTravel.width,
                y: p.y - face.headNod * Self.headTravel.height)
    }

    /// Tilt rotates the whole head.
    func tilted(_ p: CGPoint) -> CGPoint {
        let a = face.headTilt * Self.maxTilt
        return CGPoint(x: p.x * cos(a) - p.y * sin(a), y: p.x * sin(a) + p.y * cos(a))
    }

    func place(_ x: Double, _ y: Double) -> CGPoint { tilted(slid(CGPoint(x: x, y: y))) }

    var mouthHalfWidth: Double { 0.35 + 0.05 * max(0, (face.mouthLeft + face.mouthRight) / 2) - 0.09 * max(0, face.lips) }
    static let eyeY = -0.12, browY = -0.43, mouthY = 0.62
    var lowerLipY: Double { Self.mouthY + 0.08 + face.mouthOpen * Self.openTravel }

    func point(_ handle: FaceHandle) -> CGPoint {
        switch handle {
        case .browLeft: place(0.42, Self.browY - face.browLeft * Self.browTravel)
        case .browRight: place(-0.42, Self.browY - face.browRight * Self.browTravel)
        case .lidLeft: place(0.53, Self.eyeY - Self.opening(face.eyeLeft) * 0.8)
        case .lidRight: place(-0.53, Self.eyeY - Self.opening(face.eyeRight) * 0.8)
        case .pupilLeft: place(0.40 + face.gazeX * Self.gazeTravel.width, Self.eyeY - face.gazeY * Self.gazeTravel.height)
        case .pupilRight: place(-0.40 + face.gazeX * Self.gazeTravel.width, Self.eyeY - face.gazeY * Self.gazeTravel.height)
        case .mouthLeft: place(mouthHalfWidth, Self.mouthY - face.mouthLeft * Self.cornerTravel)
        case .mouthRight: place(-mouthHalfWidth, Self.mouthY - face.mouthRight * Self.cornerTravel)
        case .lowerLip: place(0, lowerLipY)
        case .nose: place(0, 0.24)
        case .crown: tilted(CGPoint(x: 0, y: -1.36))
        }
    }

    /// The face after dragging `handle` by `delta` (same units). `paired` moves both sides together.
    func dragged(_ handle: FaceHandle, by delta: CGSize, paired: Bool) -> FaceExpression {
        // Into the head's own directions.
        let a = -face.headTilt * Self.maxTilt
        let dx = delta.width * cos(a) - delta.height * sin(a), dy = delta.width * sin(a) + delta.height * cos(a)
        var out = face
        func clamp(_ v: Double, _ low: Double = -1) -> Double {
            let v = min(max(v, low), 1)
            return abs(v) < 0.04 ? 0 : v
        }
        func pair(_ left: WritableKeyPath<FaceExpression, Double>, _ right: WritableKeyPath<FaceExpression, Double>, isLeft: Bool, _ change: Double) {
            let key = isLeft ? left : right
            out[keyPath: key] = clamp(face[keyPath: key] + change)
            if paired { out[keyPath: isLeft ? right : left] = out[keyPath: key] }
        }
        switch handle {
        case .browLeft, .browRight: pair(\.browLeft, \.browRight, isLeft: handle == .browLeft, -dy / Self.browTravel)
        case .lidLeft, .lidRight: pair(\.eyeLeft, \.eyeRight, isLeft: handle == .lidLeft, -dy / 0.1)
        case .pupilLeft, .pupilRight:
            out.gazeX = clamp(face.gazeX + dx / Self.gazeTravel.width)
            out.gazeY = clamp(face.gazeY - dy / Self.gazeTravel.height)
        case .mouthLeft, .mouthRight: pair(\.mouthLeft, \.mouthRight, isLeft: handle == .mouthLeft, -dy / Self.cornerTravel)
        case .lowerLip: out.mouthOpen = clamp(face.mouthOpen + dy / Self.openTravel, 0)
        case .nose:
            out.headTurn = clamp(face.headTurn + dx / Self.headTravel.width)
            out.headNod = clamp(face.headNod - dy / Self.headTravel.height)
        case .crown: out.headTilt = clamp(face.headTilt + delta.width / (1.36 * sin(Self.maxTilt)))
        }
        return out
    }
}
