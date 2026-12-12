import AppKit
import ImageIO
import UniformTypeIdentifiers
import Vision
import simd

/// On-device Vision work for references: body pose (→ stick figure + description) and an automatic head crop.
/// Nothing here leaves the Mac.
enum ReferenceVision {
    /// Joints we use, by Vision's name, with readable names (the subject's own left/right).
    static let jointNames: [HumanBodyPoseObservation.JointName: String] = [
        .nose: "nose", .leftEye: "leftEye", .rightEye: "rightEye", .leftEar: "leftEar", .rightEar: "rightEar",
        .neck: "neck", .leftShoulder: "leftShoulder", .rightShoulder: "rightShoulder",
        .leftElbow: "leftElbow", .rightElbow: "rightElbow", .leftWrist: "leftWrist", .rightWrist: "rightWrist",
        .root: "root", .leftHip: "leftHip", .rightHip: "rightHip", .leftKnee: "leftKnee", .rightKnee: "rightKnee",
        .leftAnkle: "leftAnkle", .rightAnkle: "rightAnkle",
    ]

    /// Limbs as (from, to, OpenPose-style color).
    static let limbs: [(String, String, NSColor)] = [
        ("neck", "rightShoulder", NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)),
        ("neck", "leftShoulder", NSColor(srgbRed: 1, green: 0.33, blue: 0, alpha: 1)),
        ("rightShoulder", "rightElbow", NSColor(srgbRed: 1, green: 0.67, blue: 0, alpha: 1)),
        ("rightElbow", "rightWrist", NSColor(srgbRed: 1, green: 1, blue: 0, alpha: 1)),
        ("leftShoulder", "leftElbow", NSColor(srgbRed: 0.67, green: 1, blue: 0, alpha: 1)),
        ("leftElbow", "leftWrist", NSColor(srgbRed: 0.33, green: 1, blue: 0, alpha: 1)),
        ("neck", "rightHip", NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)),
        ("rightHip", "rightKnee", NSColor(srgbRed: 0, green: 1, blue: 0.33, alpha: 1)),
        ("rightKnee", "rightAnkle", NSColor(srgbRed: 0, green: 1, blue: 0.67, alpha: 1)),
        ("neck", "leftHip", NSColor(srgbRed: 0, green: 1, blue: 1, alpha: 1)),
        ("leftHip", "leftKnee", NSColor(srgbRed: 0, green: 0.67, blue: 1, alpha: 1)),
        ("leftKnee", "leftAnkle", NSColor(srgbRed: 0, green: 0.33, blue: 1, alpha: 1)),
        ("neck", "nose", NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)),
        ("nose", "rightEye", NSColor(srgbRed: 0.33, green: 0, blue: 1, alpha: 1)),
        ("rightEye", "rightEar", NSColor(srgbRed: 0.67, green: 0, blue: 1, alpha: 1)),
        ("nose", "leftEye", NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)),
        ("leftEye", "leftEar", NSColor(srgbRed: 1, green: 0, blue: 0.67, alpha: 1)),
    ]

    struct Result: Sendable {
        /// Everyone found, left to right. People much smaller than the largest one start as not included.
        var people: [FigurePerson] = []
        /// The largest figure: edited first.
        var main: UUID?

        /// Puts what was found on a reference.
        func apply(to reference: inout ReferenceImage) { reference.setPeople(people, active: main) }
    }

    /// Runs pose and face detection on a reference image.
    static func analyze(_ image: CGImage) async -> Result {
        let aspect = Double(image.width) / Double(max(image.height, 1))
        var poses: [PoseData] = []
        var observations = (try? await DetectHumanBodyPoseRequest().perform(on: image)) ?? []
        // Vision's first search after launch can come back empty, without an error, on an image that works the second time.
        if observations.isEmpty { observations = (try? await DetectHumanBodyPoseRequest().perform(on: image)) ?? [] }
        for observation in observations {
            var joints: [String: CGPoint] = [:]
            for (name, joint) in observation.allJoints() where joint.confidence > 0.3 {
                guard let key = jointNames[name] else { continue }
                // Vision is bottom-left origin; we store top-left.
                joints[key] = CGPoint(x: joint.location.x, y: 1 - joint.location.y)
            }
            if joints.count >= 5 { poses.append(PoseData(joints: joints, description: describe(joints, aspect: aspect))) }
        }
        let faces = ((try? await DetectFaceRectanglesRequest().perform(on: image)) ?? []).map { face in
            // Top-left origin.
            CGRect(x: face.boundingBox.origin.x, y: 1 - face.boundingBox.origin.y - face.boundingBox.height,
                   width: face.boundingBox.width, height: face.boundingBox.height)
        }
        return people(poses: poses, faces: faces, aspect: aspect)
    }

    /// Sorts out who is who: drops a body found twice, gives each person their own face, orders them left to right.
    static func people(poses: [PoseData], faces: [CGRect], aspect: Double) -> Result {
        func size(_ pose: PoseData) -> Double { pose.box.map { hypot($0.width * aspect, $0.height) } ?? 0 }
        var kept: [PoseData] = []
        for pose in poses.sorted(by: { size($0) > size($1) }) where !kept.contains(where: { $0.isSameBody(as: pose, aspect: aspect) }) {
            kept.append(pose)
        }
        kept = Array(kept.prefix(ReferenceImage.maxPeople))
        let faces = faces.sorted { $0.width * $0.height > $1.width * $1.height }
        guard let largest = kept.first else {
            var person = FigurePerson()
            person.headCrop = faces.first.flatMap(headCrop(around:))
            return Result(people: [person], main: person.id)
        }
        // Each face goes to the figure whose head is in it.
        var free = faces
        var people: [(person: FigurePerson, x: Double)] = []
        for pose in kept {
            var person = FigurePerson(pose: pose)
            let head = ["nose", "leftEye", "rightEye"].compactMap { pose.joints[$0] }
            if let at = free.firstIndex(where: { face in
                let area = face.insetBy(dx: -face.width * 0.15, dy: -face.height * 0.15)
                return head.contains { area.contains($0) }
            }) {
                person.headCrop = headCrop(around: free.remove(at: at))
            } else if kept.count == 1, let face = faces.first {
                person.headCrop = headCrop(around: face)
            }
            person.included = size(pose) >= size(largest) * 0.4
            people.append((person, Double(pose.center?.x ?? 0)))
        }
        let main = people[0].person.id
        return Result(people: people.sorted { $0.x < $1.x }.map(\.person), main: main)
    }

    /// Grows a face box generously for hair, chin and a little shoulder.
    private static func headCrop(around face: CGRect) -> CGRect? {
        let w = face.width, h = face.height
        let crop = CGRect(x: face.minX - w * 0.8, y: face.minY - h * 0.9, width: w * 2.6, height: h * 2.6)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return crop.isNull || crop.width <= 0.02 ? nil : crop
    }

    // MARK: Perspective from 3D

    /// Estimates camera angle, orientation, lean and limb depth with Vision's 3D body pose.
    /// Returns nil when there's no usable 3D pose (e.g. the body is too cropped).
    static func estimatePerspective(_ image: CGImage, pose2D: PoseData?) async -> PosePerspective? {
        guard let observation = try? await DetectHumanBodyPose3DRequest().perform(on: image).first else { return nil }
        let joints = observation.allJoints()
        func pos(_ name: HumanBodyPose3DObservation.JointName) -> SIMD3<Float>? {
            guard let j = joints[name] else { return nil }
            let c = j.position.columns.3
            return SIMD3(c.x, c.y, c.z)
        }
        guard let ls = pos(.leftShoulder), let rs = pos(.rightShoulder), let root = pos(.root) else { return nil }
        let top = pos(.centerShoulder) ?? (ls + rs) / 2
        let cam4 = observation.cameraOriginMatrix.columns.3
        let camera = SIMD3(cam4.x, cam4.y, cam4.z)

        var result = PosePerspective()
        let up = SIMD3<Float>(0, 1, 0)
        func horizontal(_ v: SIMD3<Float>) -> SIMD3<Float> { simd_normalize(SIMD3(v.x, 0, v.z) + SIMD3(0, 0, 1e-6)) }
        let toCamera = horizontal(camera - root)

        // Camera angle: elevation of the camera seen from the chest.
        let chest = (top + root) / 2
        let d = camera - chest
        let elevation = atan2(d.y, simd_length(SIMD2(d.x, d.z))) * 180 / .pi
        result.cameraAngle = elevation > 65 ? "Bird's-eye" : elevation > 15 ? "High angle"
            : elevation < -60 ? "Worm's-eye" : elevation < -12 ? "Low angle" : "Eye level"

        // Orientation: how the shoulder line sits relative to the camera, plus whether the face is visible (2D).
        let shoulders = horizontal(rs - ls)
        let across = abs(simd_dot(shoulders, toCamera))       // 1 = shoulders point at camera (profile)
        let faceVisible = pose2D?.joints["nose"] != nil
        if across > 0.85 {
            // Profile: the side whose shoulder is nearer the camera faces away.
            let leftNearer = simd_dot(ls - rs, toCamera) > 0
            result.orientation = leftNearer ? "Profile right" : "Profile left"
        } else if across > 0.35 {
            let leftNearer = simd_dot(ls - rs, toCamera) > 0
            if faceVisible { result.orientation = leftNearer ? "3/4 left" : "3/4 right" }
            else { result.orientation = "Back to camera" }
        } else {
            result.orientation = faceVisible ? "Facing camera" : "Back to camera"
        }

        // Lean: spine direction relative to vertical and to the camera.
        let spine = simd_normalize(top - root)
        let towardCamera = simd_dot(spine, toCamera)
        let sideways = simd_dot(spine, shoulders)
        if simd_dot(spine, up) > 0.94 {
            // The 3D guess says upright even for many bent-over bodies; the 2D joints know better.
            let aspect = Double(image.width) / Double(max(image.height, 1))
            let low = pose2D.map { posture($0.joints, aspect: aspect).headBelowHips } ?? false
            result.lean = low ? nil : "Upright"
        }
        else if towardCamera > 0.25 { result.lean = "Leaning toward camera" }
        else if towardCamera < -0.25 { result.lean = "Leaning back" }
        else if abs(sideways) > 0.2 { result.lean = sideways > 0 ? "Leaning right" : "Leaning left" }

        // Limb depth: does the limb point toward or away from the camera?
        let toCam3 = simd_normalize(camera - chest)
        let limbs: [(String, HumanBodyPose3DObservation.JointName, HumanBodyPose3DObservation.JointName)] = [
            ("leftUpperArm", .leftShoulder, .leftElbow), ("leftForearm", .leftElbow, .leftWrist),
            ("rightUpperArm", .rightShoulder, .rightElbow), ("rightForearm", .rightElbow, .rightWrist),
            ("leftThigh", .leftHip, .leftKnee), ("leftShin", .leftKnee, .leftAnkle),
            ("rightThigh", .rightHip, .rightKnee), ("rightShin", .rightKnee, .rightAnkle),
        ]
        // Only parts whose end is actually visible in the photo (3D fills in hidden limbs with guesses).
        for (limb, a, b) in limbs {
            guard let end = partLines.first(where: { $0.part == limb })?.to, pose2D?.joints[end] != nil else { continue }
            guard let p = pos(a), let q = pos(b), simd_length(q - p) > 0.05 else { continue }
            let dot = simd_dot(simd_normalize(q - p), toCam3)
            result.limbDepth[limb] = dot > 0.55 ? .toward : dot < -0.55 ? .away : .neutral
        }

        // Framing from the 2D joints that are visible.
        result.framing = framing(from: pose2D)
        return result
    }

    static func framing(from pose: PoseData?) -> String? {
        guard let j = pose?.joints else { return nil }
        if j["leftAnkle"] != nil || j["rightAnkle"] != nil { return "Full body" }
        if j["leftKnee"] != nil || j["rightKnee"] != nil { return "Three-quarter (knees up)" }
        if j["leftHip"] != nil || j["rightHip"] != nil { return "Waist up" }
        return "Close-up"
    }

    /// The lines of each part that can be marked toward or away from the camera.
    static let partLines: [(part: String, from: String, to: String)] = [
        ("leftUpperArm", "leftShoulder", "leftElbow"), ("leftForearm", "leftElbow", "leftWrist"),
        ("rightUpperArm", "rightShoulder", "rightElbow"), ("rightForearm", "rightElbow", "rightWrist"),
        ("leftThigh", "leftHip", "leftKnee"), ("leftShin", "leftKnee", "leftAnkle"),
        ("rightThigh", "rightHip", "rightKnee"), ("rightShin", "rightKnee", "rightAnkle"),
        ("shoulders", "neck", "leftShoulder"), ("shoulders", "neck", "rightShoulder"),
        ("torso", "neck", "leftHip"), ("torso", "neck", "rightHip"),
        ("hips", "leftHip", "rightHip"),
    ]

    /// The part whose line is nearest a point, for pointing at and clicking the figure. Normalized coordinates;
    /// `reach` is a share of the image's height.
    static func part(at point: CGPoint, pose: PoseData, aspect: Double, reach: Double) -> String? {
        func scaled(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * aspect, y: p.y) }
        let c = scaled(point)
        var best: (String, Double)?
        for (part, a, b) in partLines {
            guard let p = pose.joints[a].map(scaled), let q = pose.joints[b].map(scaled) else { continue }
            let dx = q.x - p.x, dy = q.y - p.y
            let len = dx * dx + dy * dy
            let t = len > 0 ? max(0, min(1, ((c.x - p.x) * dx + (c.y - p.y) * dy) / len)) : 0
            let d = hypot(c.x - (p.x + t * dx), c.y - (p.y + t * dy))
            if d < (best?.1 ?? reach) { best = (part, d) }
        }
        return best?.0
    }

    /// Where a part's marker goes: the middle of its line, or on the nearer side for shoulders and hips.
    static func markerPoint(_ part: String, depth: LimbDepth, pose: PoseData) -> CGPoint? {
        func between(_ a: String, _ b: String, _ t: Double) -> CGPoint? {
            guard let p = pose.joints[a], let q = pose.joints[b] else { return nil }
            return CGPoint(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t)
        }
        switch part {
        case "shoulders": return between("neck", depth == .toward ? "leftShoulder" : "rightShoulder", 0.6)
        case "hips": return between("leftHip", "rightHip", depth == .toward ? 0.2 : 0.8)
        case "torso":
            guard let l = between("neck", "leftHip", 0.5), let r = between("neck", "rightHip", 0.5) else {
                return between("neck", "leftHip", 0.5) ?? between("neck", "rightHip", 0.5)
            }
            return CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2)
        default: return partLines.first { $0.part == part }.flatMap { between($0.from, $0.to, 0.5) }
        }
    }

    /// A neutral standing figure (facing the camera) to drag into shape when no pose was found.
    static func defaultFigure(aspect: Double) -> PoseData {
        let w = min(1, 0.45 / max(aspect, 0.3))   // keep proportions on wide images
        func x(_ v: Double) -> Double { 0.5 + (v - 0.5) * w }
        let j: [String: CGPoint] = [
            "nose": CGPoint(x: x(0.5), y: 0.15), "leftEye": CGPoint(x: x(0.52), y: 0.13), "rightEye": CGPoint(x: x(0.48), y: 0.13),
            "leftEar": CGPoint(x: x(0.54), y: 0.14), "rightEar": CGPoint(x: x(0.46), y: 0.14), "neck": CGPoint(x: x(0.5), y: 0.22),
            "leftShoulder": CGPoint(x: x(0.58), y: 0.24), "rightShoulder": CGPoint(x: x(0.42), y: 0.24),
            "leftElbow": CGPoint(x: x(0.61), y: 0.38), "rightElbow": CGPoint(x: x(0.39), y: 0.38),
            "leftWrist": CGPoint(x: x(0.62), y: 0.5), "rightWrist": CGPoint(x: x(0.38), y: 0.5),
            "root": CGPoint(x: x(0.5), y: 0.5), "leftHip": CGPoint(x: x(0.55), y: 0.52), "rightHip": CGPoint(x: x(0.45), y: 0.52),
            "leftKnee": CGPoint(x: x(0.56), y: 0.7), "rightKnee": CGPoint(x: x(0.44), y: 0.7),
            "leftAnkle": CGPoint(x: x(0.56), y: 0.88), "rightAnkle": CGPoint(x: x(0.44), y: 0.88),
        ]
        return PoseData(joints: j, description: describe(j, aspect: aspect))
    }

    // MARK: Pose description

    enum Posture: Equatable {
        case usual
        /// Bent far forward: the head is lower than the hips, the legs go down from the hips.
        case bentOnKnees, bentOnFeet, bent
        /// The head is lower than the hips and the legs go up from them: lying head first, or upside down.
        case headFirst

        var headBelowHips: Bool { self != .usual }
    }

    /// Whether the head end of the body is lower in the picture than the hips, and where the legs are then.
    static func posture(_ j: [String: CGPoint], aspect: Double) -> Posture {
        func p(_ name: String) -> CGPoint? { j[name].map { CGPoint(x: $0.x * aspect, y: $0.y) } }
        func middle(_ a: String, _ b: String) -> CGPoint? {
            guard let a = p(a), let b = p(b) else { return p(a) ?? p(b) }
            return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        }
        guard let neck = p("neck") ?? middle("leftShoulder", "rightShoulder"),
              let hips = middle("leftHip", "rightHip") ?? p("root") else { return .usual }
        // Clearly lower, not just a body lying level.
        guard neck.y - hips.y > hypot(neck.x - hips.x, neck.y - hips.y) * 0.35 else { return .usual }
        guard let knees = middle("leftKnee", "rightKnee") else { return .bent }
        let thigh = hypot(knees.x - hips.x, knees.y - hips.y)
        if knees.y < hips.y - thigh * 0.2 { return .headFirst }
        guard let ankles = middle("leftAnkle", "rightAnkle") else { return .bent }
        // Kneeling: the shins lie back on the ground, so the ankles aren't much lower than the knees.
        return ankles.y < knees.y + thigh * 0.35 ? .bentOnKnees : .bentOnFeet
    }

    /// "The subject's left hand rests flat on the subject's left buttock."
    private static func handSentence(_ side: String, on place: String, joints j: [String: CGPoint], aspect: Double) -> String {
        /// The buttock, hip, thigh or knee nearest the wrist: a hand can reach across the body.
        func near(_ part: String) -> String {
            guard let w = j["\(side)Wrist"], let l = j["left\(part)"], let r = j["right\(part)"] else { return side }
            return hypot((w.x - l.x) * aspect, w.y - l.y) <= hypot((w.x - r.x) * aspect, w.y - r.y) ? "left" : "right"
        }
        let hand = "The subject's \(side) hand"
        switch place {
        case "Buttock": return "\(hand) rests flat on the subject's \(near("Hip")) buttock (not the hip, not the thigh)."
        case "Hip": return "\(hand) rests on the subject's \(near("Hip")) hip."
        case "Lower back": return "\(hand) rests on the subject's lower back."
        case "Thigh": return "\(hand) rests on the subject's \(near("Knee")) thigh."
        case "Knee": return "\(hand) rests on the subject's \(near("Knee")) knee."
        case "Ground": return "\(hand) is flat on the ground."
        case "Face": return "\(hand) touches the subject's face."
        case "Hair": return "\(hand) is in the subject's hair."
        default: return "\(hand) \(place.trimmingCharacters(in: CharacterSet(charactersIn: ". ")))."
        }
    }

    /// A plain-language description of the pose from 2D joints (the subject's own left/right). `hands`: what the
    /// user says each hand rests on ("left"/"right").
    static func describe(_ j: [String: CGPoint], aspect: Double, hands: [String: String] = [:]) -> String {
        // Work in a space where x and y have the same scale.
        func p(_ name: String) -> CGPoint? { j[name].map { CGPoint(x: $0.x * aspect, y: $0.y) } }
        func dist(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
        func angle(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Double {
            let v1 = CGVector(dx: a.x - b.x, dy: a.y - b.y), v2 = CGVector(dx: c.x - b.x, dy: c.y - b.y)
            let dot = v1.dx * v2.dx + v1.dy * v2.dy
            let m = hypot(v1.dx, v1.dy) * hypot(v2.dx, v2.dy)
            return m > 0 ? Foundation.acos(Double(max(-1, min(1, dot / m)))) * 180 / Double.pi : 180
        }
        func tilt(_ a: CGPoint, _ b: CGPoint) -> Double { atan2(b.y - a.y, b.x - a.x) * 180 / .pi }

        let posture = posture(j, aspect: aspect)
        var lines: [String] = []

        // What the user chose comes first and is certain.
        let chosen = ["left", "right"].compactMap { side in
            hands[side].map { handSentence(side, on: $0, joints: j, aspect: aspect) }
        }
        if !chosen.isEmpty {
            lines.append("Hand placement, chosen by the user: " + chosen.joined(separator: " ")
                + " State this clearly in every prompt; it goes before anything else about the arms.")
        }

        // Facing
        let hasFace = j["nose"] != nil && (j["leftEye"] != nil || j["rightEye"] != nil)
        if let ls = p("leftShoulder"), let rs = p("rightShoulder") {
            if !hasFace && (j["leftEar"] != nil || j["rightEar"] != nil) {
                lines.append("Seen from behind, facing away from the camera.")
            } else if dist(ls, rs) < 0.06 {
                lines.append("Body turned sideways (profile) to the camera.")
            } else if ls.x < rs.x {
                lines.append("Back mostly toward the camera.")
            } else if j["leftEye"] != nil && j["rightEye"] != nil {
                lines.append("Facing the camera.")
            } else {
                lines.append("Turned in a three-quarter view.")
            }
        }

        // Overall posture
        let torso: Double? = { if let n = p("neck"), let r = p("root") { return dist(n, r) } else { return nil } }()
        switch posture {
        case .bentOnKnees:
            lines.append("Bent far forward on the knees: the hips are raised higher than the head, the torso slopes down, and the head and shoulders are low near the ground. Not standing, not upright.")
        case .bentOnFeet:
            lines.append("On the feet and bent far forward from the hips: the torso and head hang lower than the hips. Not upright.")
        case .bent:
            lines.append("Bent far forward: the hips are higher than the head, the torso slopes down and the head is low. Not upright.")
        case .headFirst:
            lines.append("The head is lower in the picture than the hips, and the legs go up from the hips (lying with the head toward the camera, or upside down). Not standing.")
        case .usual: break
        }
        if posture == .usual, let n = p("neck"), let r = p("root") {
            let lean = tilt(n, r) - 90
            if abs(lean) > 50 { lines.append("Lying down or reclining.") }
            else if abs(lean) > 12 { lines.append("Torso leaning to the subject's \(lean > 0 ? "right" : "left").") }
        }
        let thighs = [("left", p("leftHip"), p("leftKnee"), p("leftAnkle")), ("right", p("rightHip"), p("rightKnee"), p("rightAnkle"))]
        let horizontalThighs = thighs.filter { _, hip, knee, _ in
            guard let hip, let knee else { return false }
            return abs(knee.y - hip.y) < dist(hip, knee) * 0.45
        }
        if posture != .usual {}   // said above
        else if horizontalThighs.count == 2 { lines.append("Sitting, thighs roughly horizontal.") }
        else if horizontalThighs.count == 1 { lines.append("One thigh raised or crossed (sitting or perched).") }
        else if j["leftKnee"] != nil || j["rightKnee"] != nil { lines.append("Standing.") }

        // Head
        if let le = p("leftEye") ?? p("leftEar"), let re = p("rightEye") ?? p("rightEar") {
            let t = tilt(re, le)
            if abs(t) > 10 && abs(t) < 80 { lines.append("Head tilted toward the subject's \(t > 0 ? "left" : "right") shoulder.") }
        }
        if posture == .usual, let nose = p("nose"), let neck = p("neck"), let torso, nose.y > neck.y - torso * 0.12 {
            lines.append("Head bowed, looking down.")
        }

        // Arms
        for side in ["left", "right"] {
            guard let s = p("\(side)Shoulder"), let w = p("\(side)Wrist") else { continue }
            var parts: [String] = []
            if posture.headBelowHips {
                // Higher in the picture is toward the hips here, not up in the air.
                if let r = p("root") ?? p("\(side)Hip") {
                    if dist(w, r) < dist(s, r) * 0.75 { parts.append("reaching back along the body toward the hips") }
                    else if w.y > s.y { parts.append("stretched out low, along the ground") }
                }
            }
            else if let nose = p("nose"), w.y < nose.y { parts.append("raised above the head") }
            else if w.y < s.y { parts.append("raised above shoulder height") }
            if let e = p("\(side)Elbow") {
                let a = angle(s, e, w)
                if a < 70 { parts.append("sharply bent") } else if a < 140 { parts.append("bent at the elbow") } else { parts.append("mostly straight") }
            }
            // Guesses only where the user hasn't said it.
            if hands[side] == nil {
                if let hip = p("\(side)Hip"), let torso, dist(w, hip) < torso * 0.25 {
                    // A straight arm hanging down ends by the hip without resting on it.
                    let hangs = posture == .usual && (p("\(side)Elbow").map { angle(s, $0, w) >= 140 } ?? true)
                    parts.append(posture.headBelowHips ? "hand by the hips" : hangs ? "hand by the side" : "hand resting on the hip")
                }
                if let nose = p("nose"), let torso, dist(w, nose) < torso * 0.35 { parts.append("hand near the face or head") }
                if posture == .usual, let n = p("neck"), w.y > s.y, abs(w.x - n.x) < 0.04 { parts.append("hand in front of the body") }
            }
            if !parts.isEmpty { lines.append("The subject's \(side) arm: " + parts.joined(separator: ", ") + ".") }
        }

        // Hips, weight and legs
        if let lh = p("leftHip"), let rh = p("rightHip"), dist(lh, rh) > 0.02 {
            let t = tilt(rh, lh)
            if abs(t) > 6 && abs(t) < 80 {
                // The higher hip is usually over the weight-bearing leg.
                lines.append("Hips tilted; weight on the subject's \(lh.y < rh.y ? "left" : "right") leg (contrapposto).")
            }
            if let la = p("leftAnkle"), let ra = p("rightAnkle") {
                let hipWidth = dist(lh, rh)
                if dist(la, ra) > hipWidth * 2.2 { lines.append("Legs apart in a wide stance.") }
                else if (la.x - ra.x) * (lh.x - rh.x) < 0 { lines.append("Legs crossed at the ankles or shins.") }
            }
        }
        for side in ["left", "right"] {
            if let h = p("\(side)Hip"), let k = p("\(side)Knee"), let a = p("\(side)Ankle"), angle(h, k, a) < 150 {
                lines.append("The subject's \(side) knee is bent.")
            }
        }
        return lines.isEmpty ? "A person; the pose could only be partly detected." : lines.joined(separator: " ")
    }

    // MARK: Body location of a box

    /// Where on the body a box sits, e.g. "left forearm" or "upper back".
    static func bodyLocation(of rect: CGRect, pose: PoseData?) -> String? {
        guard let j = pose?.joints, !j.isEmpty else { return nil }
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let facingAway = j["nose"] == nil || ((j["leftShoulder"]?.x ?? 1) < (j["rightShoulder"]?.x ?? 0))
        var segments: [(String, CGPoint, CGPoint)] = []
        func add(_ name: String, _ a: String, _ b: String) {
            if let p = j[a], let q = j[b] { segments.append((name, p, q)) }
        }
        add("left upper arm", "leftShoulder", "leftElbow"); add("left forearm", "leftElbow", "leftWrist")
        add("right upper arm", "rightShoulder", "rightElbow"); add("right forearm", "rightElbow", "rightWrist")
        add("left thigh", "leftHip", "leftKnee"); add("left shin", "leftKnee", "leftAnkle")
        add("right thigh", "rightHip", "rightKnee"); add("right shin", "rightKnee", "rightAnkle")
        add(facingAway ? "left shoulder blade" : "left shoulder", "neck", "leftShoulder")
        add(facingAway ? "right shoulder blade" : "right shoulder", "neck", "rightShoulder")
        add(facingAway ? "upper back" : "chest", "neck", "root")
        add("neck", "nose", "neck")
        if let r = j["root"], let lh = j["leftHip"] { segments.append((facingAway ? "lower back" : "lower belly", r, lh)) }

        func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Double {
            let dx = b.x - a.x, dy = b.y - a.y
            let len = dx * dx + dy * dy
            let t = len > 0 ? max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len)) : 0
            return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
        }
        return segments.min { distance(c, $0.1, $0.2) < distance(c, $1.1, $1.2) }?.0
    }

    // MARK: Stick figure

    /// Each person's colour when there are several: the subject's left side lighter, the right side darker.
    static func tint(_ index: Int, left: Bool? = nil) -> NSColor {
        let hues: [CGFloat] = [0.08, 0.56, 0.36, 0.88, 0.15, 0.74]
        let hue = hues[index % hues.count]
        switch left {
        case true?: return NSColor(hue: hue, saturation: 0.5, brightness: 1, alpha: 1)
        case false?: return NSColor(hue: hue, saturation: 1, brightness: 0.78, alpha: 1)
        case nil: return NSColor(hue: hue, saturation: 0.8, brightness: 0.95, alpha: 1)
        }
    }

    /// The colour of one line: the standard OpenPose one, or the person's own.
    static func lineColor(_ a: String, _ b: String, standard: NSColor, person: Int?) -> NSColor {
        guard let person else { return standard }
        let name = b == "nose" ? a : b
        return tint(person, left: name.hasPrefix("left") ? true : name.hasPrefix("right") ? false : nil)
    }

    /// OpenPose-style stick figure on black (usable as a ControlNet pose image).
    static func stickFigure(_ pose: PoseData, width: Int, height: Int) -> CGImage? {
        stickFigures([(pose, nil, nil)], width: width, height: height)
    }

    /// Several figures in one picture, the last one in front. `person` gives a figure its own colour, `letter` a label
    /// over its head; without them it's a plain OpenPose figure.
    static func stickFigures(_ figures: [(pose: PoseData, person: Int?, letter: String?)], width: Int, height: Int) -> CGImage? {
        let maxSide = 768.0
        let scale = min(1, maxSide / Double(max(width, height)))
        let w = max(Int(Double(width) * scale), 64), h = max(Int(Double(height) * scale), 64)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let lineWidth = max(4, Double(min(w, h)) / 70)
        ctx.setLineCap(.round)
        ctx.setLineWidth(lineWidth)
        for figure in figures {
            func point(_ name: String) -> CGPoint? {
                figure.pose.joints[name].map { CGPoint(x: $0.x * Double(w), y: (1 - $0.y) * Double(h)) }
            }
            for (a, b, color) in limbs {
                guard let p = point(a), let q = point(b) else { continue }
                ctx.setStrokeColor(lineColor(a, b, standard: color, person: figure.person).withAlphaComponent(figure.person == nil ? 0.85 : 1).cgColor)
                ctx.move(to: p)
                ctx.addLine(to: q)
                ctx.strokePath()
            }
            for (_, location) in figure.pose.joints {
                let p = CGPoint(x: location.x * Double(w), y: (1 - location.y) * Double(h))
                ctx.setFillColor(CGColor(gray: 1, alpha: 1))
                ctx.fillEllipse(in: CGRect(x: p.x - lineWidth * 0.7, y: p.y - lineWidth * 0.7, width: lineWidth * 1.4, height: lineWidth * 1.4))
            }
        }
        // Letters last, so no figure covers them.
        for figure in figures {
            guard let letter = figure.letter, let at = labelPoint(figure.pose) else { continue }
            let size = max(lineWidth * 4.5, 18)
            let text = NSAttributedString(string: letter, attributes: [
                .font: NSFont.boldSystemFont(ofSize: size),
                .foregroundColor: figure.person.map { tint($0) } ?? .white,
            ])
            let line = CTLineCreateWithAttributedString(text)
            let wide = CTLineGetTypographicBounds(line, nil, nil, nil)
            ctx.textPosition = CGPoint(x: min(max(at.x * Double(w) - wide / 2, 2), Double(w) - wide - 2),
                                       y: min(max((1 - at.y) * Double(h) + lineWidth * 2, 2), Double(h) - size))
            CTLineDraw(line, ctx)
        }
        return ctx.makeImage()
    }

    /// Just over the head (or over the highest joint there is).
    static func labelPoint(_ pose: PoseData) -> CGPoint? {
        let head = ["leftEye", "rightEye", "nose", "leftEar", "rightEar"].compactMap { pose.joints[$0] }
        return (head.isEmpty ? Array(pose.joints.values) : head).min { $0.y < $1.y }
    }

    static func pngData(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}
