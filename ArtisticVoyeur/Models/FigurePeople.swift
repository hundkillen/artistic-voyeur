import Foundation

/// One person in a reference image: their figure, directions, expression and head crop.
struct FigurePerson: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var pose: PoseData?
    var perspective = PosePerspective()
    var expression: FaceExpression?
    var headCrop: CGRect?
    var painting: PosePainting?
    /// Off = found in the image, but not sent.
    var included = true
    /// Who this is in the prompt ("the woman in the red coat"). Empty = matched by where they are in the frame.
    var role = ""
}

extension FigurePerson {
    var usedPainting: PosePainting? { painting.flatMap { $0.isUsed ? $0 : nil } }
}

/// Several people in one reference. The fields on `ReferenceImage` itself (pose, perspective, expression, headCrop) are
/// always those of the person being edited; the others wait in `people`. With one person `people` is empty.
extension ReferenceImage {
    static let maxPeople = 6

    var hasSeveralPeople: Bool { people.count > 1 }

    /// Everyone, with the edited person's current values. The camera and framing belong to the picture, so all share them.
    var allPeople: [FigurePerson] {
        guard !people.isEmpty else {
            return [FigurePerson(id: id, pose: pose, perspective: perspective, expression: expression, headCrop: headCrop, painting: painting)]
        }
        return people.map { person in
            var person = person
            if person.id == activePersonID {
                person.pose = pose
                person.perspective = perspective
                person.expression = expression
                person.headCrop = headCrop
                person.painting = painting
            }
            person.perspective.cameraAngle = perspective.cameraAngle
            person.perspective.framing = perspective.framing
            return person
        }
    }

    var activePersonID: UUID { people.contains { $0.id == activePerson } ? activePerson ?? id : people.first?.id ?? id }
    var activeIndex: Int { people.firstIndex { $0.id == activePersonID } ?? 0 }

    static func letter(_ index: Int) -> String { String(UnicodeScalar(UInt8(65 + min(max(index, 0), 25)))) }
    func letter(of person: UUID) -> String? { allPeople.firstIndex { $0.id == person }.map(Self.letter) }

    /// The people who are sent, with their letters.
    var includedPeople: [(letter: String, index: Int, person: FigurePerson)] {
        allPeople.enumerated().filter(\.element.included).map { (Self.letter($0.offset), $0.offset, $0.element) }
    }

    /// Nobody's expression comes from the photo: everyone sent has one shaped in words.
    var expressionIsWordsOnly: Bool {
        let sent = includedPeople
        return !sent.isEmpty && sent.allSatisfy { $0.person.expression != nil }
    }

    /// Makes another person the one being edited.
    mutating func select(_ person: UUID) {
        guard hasSeveralPeople, person != activePersonID else { return }
        people = allPeople
        load(person)
    }

    private mutating func load(_ person: UUID) {
        guard let next = people.first(where: { $0.id == person }) else { return }
        activePerson = person
        pose = next.pose
        perspective = next.perspective
        expression = next.expression
        headCrop = next.headCrop
        painting = next.painting
    }

    /// Everyone found in the image; the first one given as `active` is edited first.
    mutating func setPeople(_ found: [FigurePerson], active: UUID?) {
        guard let first = found.first(where: { $0.id == active }) ?? found.first else { return }
        people = found
        load(first.id)
        if found.count == 1 { people = []; activePerson = nil }
    }

    /// Adds people after the ones already here and edits the first new one.
    mutating func addPeople(_ new: [FigurePerson]) {
        let room = Self.maxPeople - allPeople.count
        guard room > 0, let first = new.first else { return }
        people = allPeople + new.prefix(room).map { person in
            var person = person
            person.perspective.cameraAngle = perspective.cameraAngle
            person.perspective.framing = perspective.framing
            return person
        }
        load(first.id)
    }

    mutating func removePerson(_ person: UUID) {
        guard hasSeveralPeople, let at = people.firstIndex(where: { $0.id == person }) else { return }
        let wasActive = activePersonID == person
        people = allPeople
        people.remove(at: at)
        if frontPerson == person { frontPerson = nil }
        if wasActive { load(people[min(at, people.count - 1)].id) }
        // Back to one person.
        if people.count == 1 { people = []; activePerson = nil; frontPerson = nil }
    }

    /// Changes whether a person is sent or who they are; their figure is changed through the reference itself.
    mutating func update(_ person: UUID, _ change: (inout FigurePerson) -> Void) {
        guard let i = people.firstIndex(where: { $0.id == person }) else { return }
        change(&people[i])
    }

    /// Runs a change on every person in turn.
    mutating func forEachPerson(_ change: (inout ReferenceImage) -> Void) {
        guard hasSeveralPeople else { change(&self); return }
        let was = activePersonID
        for person in people.map(\.id) { select(person); change(&self) }
        select(was)
    }

    // MARK: Where someone is

    /// "left in the frame", from the figures of the people who are sent.
    func place(of person: UUID) -> String? {
        let spots = includedPeople.compactMap { item -> (id: UUID, x: Double, y: Double)? in
            guard let center = item.person.usedPainting?.center() ?? item.person.pose?.center else { return nil }
            return (item.person.id, center.x, center.y)
        }
        guard spots.count > 1, let own = spots.first(where: { $0.id == person }) else { return nil }
        let xs = spots.map(\.x), ys = spots.map(\.y)
        let acrossGap = ((xs.max() ?? 0) - (xs.min() ?? 0)) * aspectRatio, downGap = (ys.max() ?? 0) - (ys.min() ?? 0)
        let across = acrossGap >= downGap * 0.5
        let order = spots.sorted { across ? $0.x < $1.x : $0.y < $1.y }.firstIndex { $0.id == own.id } ?? 0
        let names = across ? ("left in the frame", "right in the frame") : ("highest in the frame", "lowest in the frame")
        if order == 0 { return names.0 }
        if order == spots.count - 1 { return names.1 }
        return spots.count == 3 ? "in the middle" : "number \(order + 1) from the \(across ? "left" : "top")"
    }

    // MARK: Hands on someone else

    static let otherPlaces = ["Shoulder", "Upper back", "Lower back", "Waist", "Hip", "Arm", "Hand", "Thigh", "Knee", "Face", "Hair"]

    /// The edited person's pose in words.
    var activeDescription: String? {
        guard let pose, let person = allPeople.first(where: { $0.id == activePersonID }) else { return nil }
        let text = ReferenceVision.describe(pose.joints, aspect: aspectRatio, hands: hands(of: person))
        return includedPeople.count > 1 ? ReferencePayload.named(text, "Person \(Self.letter(activeIndex))") : text
    }

    /// How "on Person B's shoulder" is stored, so it follows the person and not the letter.
    static func contact(on person: UUID, place: String) -> String { "@\(person.uuidString)|\(place)" }

    /// The person and place of a stored contact, when it's on someone else.
    static func otherContact(_ stored: String) -> (person: UUID, place: String)? {
        guard stored.hasPrefix("@"), let bar = stored.firstIndex(of: "|"),
              let person = UUID(uuidString: String(stored[stored.index(after: stored.startIndex)..<bar])) else { return nil }
        return (person, String(stored[stored.index(after: bar)...]))
    }

    /// For the menu: "B's shoulder", or the place itself. nil when that person is gone.
    func contactLabel(_ stored: String) -> String? {
        guard let other = Self.otherContact(stored) else { return stored }
        return letter(of: other.person).map { "\($0)'s \(other.place.lowercased())" }
    }

    /// The hands in words the description can use. A hand on someone who isn't sent is left out.
    func hands(of person: FigurePerson) -> [String: String] {
        (person.pose?.handContacts ?? [:]).compactMapValues { stored in
            guard let other = Self.otherContact(stored) else { return stored }
            guard let target = includedPeople.first(where: { $0.person.id == other.person }) else { return nil }
            return "rests on Person \(target.letter)'s \(other.place.lowercased())"
        }
    }
}

extension PoseData {
    /// The middle of the figure's joints' box.
    var center: CGPoint? { box.map { CGPoint(x: $0.midX, y: $0.midY) } }

    var box: CGRect? {
        let xs = joints.values.map(\.x), ys = joints.values.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// The same body found twice: the joints both have lie almost on top of each other.
    func isSameBody(as other: PoseData, aspect: Double) -> Bool {
        let shared = joints.keys.filter { other.joints[$0] != nil }
        guard shared.count >= 4, let a = box, let b = other.box else { return false }
        let size = max(hypot(a.width * aspect, a.height), hypot(b.width * aspect, b.height), 0.01)
        let apart = shared.reduce(0.0) { sum, name in
            let p = joints[name]!, q = other.joints[name]!
            return sum + hypot((p.x - q.x) * aspect, p.y - q.y)
        } / Double(shared.count)
        return apart < size * 0.06
    }
}
