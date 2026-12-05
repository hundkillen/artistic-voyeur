import Foundation

/// A camera position and lens to re-describe a scene from: orbit around the subject, height,
/// distance, lens, roll and special points of view ("ant POV").
struct CameraSetup: Codable, Hashable, Sendable {
    /// Degrees around the subject: 0 = in front, 90 = from the viewer's right, ±180 = behind.
    var azimuth: Double = 0
    /// Degrees up or down: -90 = straight up from below, 0 = eye level, 90 = straight down from above.
    var elevation: Double = 0
    var distance: Distance = .medium
    var lens: Lens = .normal
    /// Dutch tilt in degrees.
    var roll: Double = 0
    var pov: POV = .none
    /// The preset this came from, for the timeline label.
    var presetName: String?

    enum Distance: String, CaseIterable, Codable, Sendable {
        case extremeCloseUp, closeUp, medium, full, wide, extremeWide
        var title: String {
            switch self {
            case .extremeCloseUp: "Extreme close-up"
            case .closeUp: "Close-up"
            case .medium: "Medium"
            case .full: "Full body"
            case .wide: "Wide"
            case .extremeWide: "Extreme wide"
            }
        }
        var phrase: String {
            switch self {
            case .extremeCloseUp: "an extreme close-up filling the frame with a single detail"
            case .closeUp: "a close-up shot"
            case .medium: "a medium shot"
            case .full: "a full shot showing the whole subject"
            case .wide: "a wide shot with plenty of surroundings"
            case .extremeWide: "an extreme wide, establishing shot where the subject is small in a vast scene"
            }
        }
    }

    enum Lens: String, CaseIterable, Codable, Sendable {
        case fisheye, ultraWide, wide, normal, portrait, telephoto, macro
        var title: String {
            switch self {
            case .fisheye: "Fisheye 8mm"
            case .ultraWide: "14mm"
            case .wide: "24mm"
            case .normal: "50mm"
            case .portrait: "85mm"
            case .telephoto: "200mm"
            case .macro: "Macro"
            }
        }
        var phrase: String {
            switch self {
            case .fisheye: "an 8mm fisheye lens with strong barrel distortion and a curved horizon"
            case .ultraWide: "a 14mm ultra-wide lens with exaggerated perspective and stretched edges"
            case .wide: "a 24mm wide-angle lens with noticeable perspective depth"
            case .normal: "a 50mm lens with natural perspective"
            case .portrait: "an 85mm portrait lens with flattering compression and soft background"
            case .telephoto: "a 200mm telephoto lens with strong compression and a shallow, blurred background"
            case .macro: "a macro lens with extremely shallow depth of field and tiny details made huge"
            }
        }
    }

    enum POV: String, CaseIterable, Codable, Sendable {
        case none, tinyCreature, firstPerson, overShoulder, securityCamera, selfie, drone
        var phrase: String? {
            switch self {
            case .none: nil
            case .tinyCreature:
                "Point of view of a tiny creature such as an ant on the ground: the camera sits a few millimetres above the surface, everything towers enormously overhead with extreme foreshortening, and ground textures (grains, blades of grass, floor seams) loom huge in the foreground."
            case .firstPerson:
                "First-person point of view through someone's own eyes in the scene: their hands, arms or body may appear at the edges of the frame, as if the viewer is standing there."
            case .overShoulder:
                "Over-the-shoulder shot: the blurred shoulder and back of a head are in the near foreground, looking past them toward the subject."
            case .securityCamera:
                "Security-camera view from a high corner of the space: wide, slightly distorted, looking down at an angle, flat utilitarian look."
            case .selfie:
                "Selfie point of view at arm's length: the camera is held by the subject, slightly above eye level, with a wide phone-camera look."
            case .drone:
                "Drone/aerial view from high in the air, showing the surroundings and layout from above."
            }
        }
    }

    // MARK: Words

    var angleText: String {
        let e = elevation
        switch e {
        case 80...: return "Top-down overhead view, looking straight down"
        case 50..<80: return "Bird's-eye view from high above"
        case 20..<50: return "High angle, looking down at the subject"
        case 8..<20: return "Slightly high angle"
        case -8..<8: return "Eye level"
        case -20 ..< -8: return "Slightly low angle"
        case -50 ..< -20: return "Low angle, looking up at the subject"
        case -80 ..< -50: return "Worm's-eye view from ground level, looking steeply up"
        default: return "From directly below, looking straight up"
        }
    }

    var sideText: String {
        let a = (azimuth.truncatingRemainder(dividingBy: 360) + 540).truncatingRemainder(dividingBy: 360) - 180
        let side = a > 0 ? "right" : "left"
        switch abs(a) {
        case ..<20: return "from the front"
        case 20..<70: return "from a three-quarter angle on the viewer's \(side)"
        case 70..<110: return "from the side (profile), on the viewer's \(side)"
        case 110..<160: return "from a three-quarter rear angle on the viewer's \(side)"
        default: return "from behind"
        }
    }

    /// The full camera description sent to the AI.
    var description: String {
        var parts: [String] = []
        if let pov = pov.phrase { parts.append(pov) }
        parts.append("\(angleText), \(sideText).")
        parts.append("Framed as \(distance.phrase), shot with \(lens.phrase).")
        if abs(roll) >= 5 { parts.append("Dutch tilt: the camera is rolled about \(Int(abs(roll).rounded()))° so the horizon runs diagonally.") }
        return parts.joined(separator: " ")
    }

    /// Short label for the timeline ("Camera: Bird's-eye, 24mm").
    var shortLabel: String {
        if let presetName { return presetName }
        return "\(angleText.components(separatedBy: ",").first ?? angleText), \(lens.title)"
    }

    // MARK: Presets

    static let presets: [(name: String, symbol: String, setup: CameraSetup)] = [
        ("Ant POV", "ant", CameraSetup(elevation: -75, distance: .full, lens: .ultraWide, pov: .tinyCreature, presetName: "Ant POV")),
        ("Worm's-eye", "arrow.up.circle", CameraSetup(elevation: -65, distance: .full, lens: .wide, presetName: "Worm's-eye")),
        ("Low angle", "arrow.up.right.circle", CameraSetup(elevation: -30, distance: .full, lens: .wide, presetName: "Low angle")),
        ("Eye level", "eye", CameraSetup(presetName: "Eye level")),
        ("High angle", "arrow.down.right.circle", CameraSetup(elevation: 35, distance: .full, presetName: "High angle")),
        ("Bird's-eye", "bird", CameraSetup(elevation: 65, distance: .wide, lens: .wide, presetName: "Bird's-eye")),
        ("Top-down", "square.dashed", CameraSetup(elevation: 90, distance: .full, lens: .wide, presetName: "Top-down")),
        ("Drone", "airplane", CameraSetup(elevation: 70, distance: .extremeWide, lens: .wide, pov: .drone, presetName: "Drone")),
        ("Profile", "person.crop.circle.badge", CameraSetup(azimuth: 90, distance: .medium, lens: .portrait, presetName: "Profile")),
        ("From behind", "arrow.uturn.backward.circle", CameraSetup(azimuth: 180, distance: .full, presetName: "From behind")),
        ("First-person", "eyes", CameraSetup(elevation: -10, distance: .medium, lens: .wide, pov: .firstPerson, presetName: "First-person POV")),
        ("Over-shoulder", "person.2", CameraSetup(azimuth: 160, distance: .medium, lens: .portrait, pov: .overShoulder, presetName: "Over-the-shoulder")),
        ("Security cam", "video", CameraSetup(azimuth: 35, elevation: 40, distance: .wide, lens: .ultraWide, pov: .securityCamera, presetName: "Security camera")),
        ("Selfie", "iphone", CameraSetup(elevation: 15, distance: .closeUp, lens: .wide, pov: .selfie, presetName: "Selfie")),
        ("Dutch tilt", "rotate.right", CameraSetup(elevation: -10, distance: .medium, roll: 20, presetName: "Dutch tilt")),
        ("Macro", "camera.macro", CameraSetup(distance: .extremeCloseUp, lens: .macro, presetName: "Macro")),
    ]
}
