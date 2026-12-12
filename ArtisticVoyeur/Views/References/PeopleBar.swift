import SwiftUI

/// The people in a reference: pick who to edit, who is sent, who they are in the prompt and who is in front.
struct PeopleBar: View {
    let referenceID: UUID
    @Environment(AnalysisController.self) private var controller

    private var index: Int? { controller.references.firstIndex { $0.id == referenceID } }

    var body: some View {
        if let index {
            let reference = controller.references[index]
            let active = reference.activePersonID
            // Scrolls when the window is small or there are many people.
            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(reference.allPeople.enumerated()), id: \.element.id) { i, person in
                    chip(i, person, isActive: person.id == active, reference: reference)
                }
                TextField("In the prompt", text: Binding(
                    get: { reference.people.first { $0.id == active }?.role ?? "" },
                    set: { new in change { $0.update(active) { $0.role = new } } }
                ), prompt: Text("\(ReferenceImage.letter(reference.activeIndex)) in the prompt, e.g. the woman in red"))
                .textFieldStyle(.roundedBorder)
                .frame(width: 250)
                .help("Who Person \(ReferenceImage.letter(reference.activeIndex)) is in your prompt. Leave it empty when it's obvious from where they are in the picture.")
                Menu {
                    Toggle("Not Stated", isOn: Binding(get: { reference.frontPerson == nil }, set: { _ in change { $0.frontPerson = nil } }))
                    ForEach(reference.includedPeople, id: \.person.id) { item in
                        Toggle("Person \(item.letter)", isOn: Binding(
                            get: { reference.frontPerson == item.person.id }, set: { _ in change { $0.frontPerson = item.person.id } }))
                    }
                } label: {
                    Label("In front: \(reference.frontPerson.flatMap { reference.letter(of: $0) } ?? "–")", systemImage: "square.2.layers.3d.top.filled")
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .fixedSize()
                .help("Who is nearest the camera where the figures overlap")
                AddPersonMenu(referenceID: referenceID)
            }
            .padding(.vertical, 3)
            }
        }
    }

    private func chip(_ i: Int, _ person: FigurePerson, isActive: Bool, reference: ReferenceImage) -> some View {
        let letter = ReferenceImage.letter(i)
        let tint = Color(nsColor: ReferenceVision.tint(i))
        return HStack(spacing: 5) {
            Button {
                change { $0.select(person.id) }
            } label: {
                HStack(spacing: 5) {
                    Circle().fill(tint).frame(width: 11, height: 11)
                    Text(isActive ? "Person \(letter)" : letter).font(.callout.weight(.semibold))
                }
                .contentShape(Rectangle())
            }
            .help(isActive ? "You're editing Person \(letter)" : "Edit Person \(letter)")
            .accessibilityAddTraits(isActive ? .isSelected : [])
            Button {
                change { $0.update(person.id) { $0.included.toggle() } }
            } label: {
                Image(systemName: person.included ? "eye" : "eye.slash")
                    .font(.caption)
                    .foregroundStyle(person.included ? .primary : .secondary)
                    .frame(width: 20, height: 18)
                    .contentShape(Rectangle())
            }
            .help(person.included ? "Person \(letter) is sent. Click to leave them out." : "Person \(letter) isn't sent. Click to include them.")
            .accessibilityLabel(person.included ? "Leave out Person \(letter)" : "Include Person \(letter)")
        }
        .buttonStyle(.plain)
        .opacity(person.included ? 1 : 0.55)
        .padding(.leading, 10)
        .padding(.trailing, 5)
        .padding(.vertical, 5)
        .glassEffect(isActive ? .regular.tint(tint.opacity(0.35)).interactive() : .regular.interactive(), in: .capsule)
        .fixedSize()
        .contextMenu {
            Button("Remove Person \(letter)", role: .destructive) { change { $0.removePerson(person.id) } }
        }
    }

    private func change(_ edit: (inout ReferenceImage) -> Void) {
        guard let index else { return }
        edit(&controller.references[index])
    }
}

/// "Add Person": look for more people in the image, or add a figure to drag into place.
struct AddPersonMenu: View {
    let referenceID: UUID
    @Environment(AnalysisController.self) private var controller
    @State private var isLooking = false
    @State private var foundNobody = false

    var body: some View {
        if let index = controller.references.firstIndex(where: { $0.id == referenceID }) {
            let reference = controller.references[index]
            Menu {
                Button("Find Everyone in the Image") {
                    isLooking = true
                    Task {
                        foundNobody = await controller.findMorePeople(for: referenceID) == 0
                        isLooking = false
                    }
                }
                Button("Add a Figure by Hand") { addFigure() }
            } label: {
                Label(isLooking ? "Looking…" : "Add Person", systemImage: "person.badge.plus")
            }
            .menuStyle(.button)
            .buttonStyle(.glass)
            .fixedSize()
            .disabled(isLooking || reference.allPeople.count >= ReferenceImage.maxPeople)
            .help("For images with several people. Each one gets their own figure, hands, directions and expression.")
            .popover(isPresented: $foundNobody) {
                Text("No one else was found. People close together or partly hidden can be missed: choose Add a Figure by Hand and drag it into place.")
                    .font(.callout)
                    .frame(width: 260)
                    .padding(14)
            }
        }
    }

    private func addFigure() {
        guard let index = controller.references.firstIndex(where: { $0.id == referenceID }) else { return }
        let reference = controller.references[index]
        var figure = ReferenceVision.defaultFigure(aspect: reference.aspectRatio)
        // Beside the others, not on top of them.
        let taken = reference.allPeople.compactMap { $0.pose?.center?.x }
        let spots = [0.5, 0.25, 0.75, 0.12, 0.88, 0.38, 0.62]
        let free = spots.max { a, b in
            (taken.map { abs($0 - a) }.min() ?? 1) < (taken.map { abs($0 - b) }.min() ?? 1)
        } ?? 0.5
        figure.moveAll(by: CGSize(width: free - (figure.center?.x ?? 0.5), height: 0))
        controller.references[index].addPeople([FigurePerson(pose: figure)])
    }
}
