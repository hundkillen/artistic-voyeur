import SwiftUI

/// The drawn face of the Face tab: a plain, friendly line drawing that shows the expression. `handles` adds the dots.
struct FaceDrawing: View {
    let face: FaceExpression
    var handles = false
    var active: FaceHandle? = nil

    /// Points per unit of the drawing.
    static func scale(_ size: CGSize) -> CGFloat { min(size.width / 2.9, size.height / 3.25) }
    static func middle(_ size: CGSize) -> CGPoint { CGPoint(x: size.width / 2, y: size.height / 2 + scale(size) * 0.05) }
    static func spot(_ p: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: middle(size).x + p.x * scale(size), y: middle(size).y + p.y * scale(size))
    }

    var body: some View {
        Canvas { context, size in draw(context, size) }
            .accessibilityLabel("Drawn face")
            .accessibilityValue(face.sentence)
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let layout = FaceLayout(face: face)
        let unit = Self.scale(size)
        func on(_ p: CGPoint) -> CGPoint { Self.spot(p, in: size) }
        /// On the face (slides with turn and nod).
        func f(_ x: Double, _ y: Double) -> CGPoint { on(layout.place(x, y)) }
        /// On the head (only tilts).
        func h(_ x: Double, _ y: Double) -> CGPoint { on(layout.tilted(CGPoint(x: x, y: y))) }
        func oval(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) -> Path {
            var path = Path()
            path.addLines((0..<36).map { i in
                let a = Double(i) / 36 * 2 * .pi
                return f(cx + cos(a) * rx, cy + sin(a) * ry)
            })
            path.closeSubpath()
            return path
        }
        func line(_ width: Double) -> StrokeStyle { StrokeStyle(lineWidth: width * unit, lineCap: .round, lineJoin: .round) }
        let ink = Color(red: 0.24, green: 0.17, blue: 0.16)
        let skin = Color(red: 0.96, green: 0.82, blue: 0.73)
        let shade = Color(red: 0.85, green: 0.62, blue: 0.53)
        let hair = Color(red: 0.36, green: 0.25, blue: 0.22)
        let lip = Color(red: 0.79, green: 0.39, blue: 0.38)

        // Hair behind, ears, head. An open mouth makes the jaw longer.
        let jaw = 1.2 + face.mouthOpen * 0.1
        var back = Path()
        back.move(to: h(0, -1.34))
        back.addCurve(to: h(1.08, 0.1), control1: h(0.85, -1.34), control2: h(1.2, -0.7))
        back.addCurve(to: h(-1.08, 0.1), control1: h(0.95, 0.75), control2: h(-0.95, 0.75))
        back.addCurve(to: h(0, -1.34), control1: h(-1.2, -0.7), control2: h(-0.85, -1.34))
        context.fill(back, with: .color(hair))
        for side in [-1.0, 1.0] {
            // The ear on the side the head turns to goes out of sight.
            guard face.headTurn * side < 0.5 else { continue }
            var ear = Path()
            ear.addLines((0..<24).map { i in
                let a = Double(i) / 24 * 2 * .pi
                return h(side * 0.95 - face.headTurn * 0.1 + cos(a) * 0.13, 0.02 + face.headNod * 0.05 + sin(a) * 0.2)
            })
            ear.closeSubpath()
            context.fill(ear, with: .color(skin))
            context.stroke(ear, with: .color(shade), style: line(0.018))
        }
        var head = Path()
        head.move(to: h(0, -1.2))
        head.addCurve(to: h(0.92, -0.1), control1: h(0.6, -1.2), control2: h(0.94, -0.75))
        head.addCurve(to: h(0, jaw), control1: h(0.9, 0.6), control2: h(0.42, jaw))
        head.addCurve(to: h(-0.92, -0.1), control1: h(-0.42, jaw), control2: h(-0.9, 0.6))
        head.addCurve(to: h(0, -1.2), control1: h(-0.94, -0.75), control2: h(-0.6, -1.2))
        context.fill(head, with: .color(skin))
        context.stroke(head, with: .color(shade), style: line(0.02))
        // Side-parted fringe, kept inside the head.
        var inHead = context
        inHead.clip(to: head)
        var fringe = Path()
        fringe.move(to: h(-1.1, -1.4))
        fringe.addLine(to: h(1.1, -1.4))
        fringe.addLine(to: h(1.1, -0.2))
        fringe.addCurve(to: h(0.25, -0.98), control1: h(0.85, -0.4), control2: h(0.75, -0.85))
        fringe.addCurve(to: h(-1.1, -0.2), control1: h(-0.45, -0.95), control2: h(-0.8, -0.6))
        fringe.closeSubpath()
        inHead.fill(fringe, with: .color(hair))
        // No skin-coloured outline across the hair.
        var inFringe = context
        inFringe.clip(to: fringe)
        inFringe.stroke(head, with: .color(hair), style: line(0.03))

        // Eyes
        for (side, open) in [(1.0, face.eyeLeft), (-1.0, face.eyeRight)] {
            let x = side * 0.40, y = FaceLayout.eyeY, half = FaceLayout.opening(open)
            if half < 0.018 {
                var shut = Path()
                shut.move(to: f(x - 0.2, y))
                shut.addQuadCurve(to: f(x + 0.2, y), control: f(x, y + 0.11))
                context.stroke(shut, with: .color(ink), style: line(0.04))
                continue
            }
            let eye = oval(x, y, 0.2, half)
            context.fill(eye, with: .color(.white))
            var inEye = context
            inEye.clip(to: eye)
            let px = x + face.gazeX * FaceLayout.gazeTravel.width, py = y - face.gazeY * FaceLayout.gazeTravel.height
            inEye.fill(oval(px, py, 0.1, 0.1), with: .color(Color(red: 0.33, green: 0.5, blue: 0.56)))
            inEye.fill(oval(px, py, 0.048, 0.048), with: .color(.black))
            inEye.fill(oval(px + 0.035, py - 0.035, 0.018, 0.018), with: .color(.white))
            context.stroke(eye, with: .color(shade), style: line(0.016))
            var lid = Path()
            lid.addLines((0...18).map { i in
                let a = Double.pi + Double(i) / 18 * .pi
                return f(x + cos(a) * 0.2, y + sin(a) * half)
            })
            context.stroke(lid, with: .color(ink), style: line(0.04))
        }

        // Brows: drawn together they slant in (angry), or up when they're raised (sad).
        for (side, lift) in [(1.0, face.browLeft), (-1.0, face.browRight)] {
            let y = FaceLayout.browY - lift * FaceLayout.browTravel
            let slant = lift > 0.2 ? -0.1 * face.frown : 0.1 * face.frown
            var brow = Path()
            brow.move(to: f(side * (0.21 - 0.06 * face.frown), y + 0.03 + slant))
            brow.addQuadCurve(to: f(side * 0.65, y + 0.05 - slant * 0.4), control: f(side * 0.44, y - 0.06))
            context.stroke(brow, with: .color(hair), style: line(0.065))
        }
        if face.frown > 0.2 {
            for side in [-1.0, 1.0] {
                var crease = Path()
                crease.move(to: f(side * 0.05, -0.42))
                crease.addLine(to: f(side * 0.04, -0.28))
                context.stroke(crease, with: .color(shade.opacity(0.4 + face.frown * 0.6)), style: line(0.024))
            }
        }

        // Nose
        var nose = Path()
        nose.move(to: f(-0.12, 0.26))
        nose.addQuadCurve(to: f(0.12, 0.26), control: f(face.headTurn * 0.08, 0.37))
        context.stroke(nose, with: .color(shade), style: line(0.032))

        // Mouth
        let w = layout.mouthHalfWidth, y = FaceLayout.mouthY, bottom = layout.lowerLipY
        let left = f(w, y - face.mouthLeft * FaceLayout.cornerTravel), right = f(-w, y - face.mouthRight * FaceLayout.cornerTravel)
        let fullness = 0.07 * (1 + face.lips * 0.6)
        // A quadratic curve only goes halfway to its control point.
        func control(_ middle: Double) -> CGPoint {
            let corners = (2 * y - (face.mouthLeft + face.mouthRight) * FaceLayout.cornerTravel) / 2
            return f(0, 2 * middle - corners)
        }
        var lips = Path()
        lips.move(to: right)
        lips.addQuadCurve(to: left, control: control(y - fullness))
        lips.addQuadCurve(to: right, control: control(bottom + fullness * 0.4))
        lips.closeSubpath()
        context.fill(lips, with: .color(lip))
        if face.mouthOpen > 0.1 {
            var inside = Path()
            inside.move(to: right)
            inside.addQuadCurve(to: left, control: control(y))
            inside.addQuadCurve(to: right, control: control(bottom - fullness * 0.6))
            inside.closeSubpath()
            context.fill(inside, with: .color(Color(red: 0.36, green: 0.12, blue: 0.14)))
            var inMouth = context
            inMouth.clip(to: inside)
            if (face.mouthLeft + face.mouthRight) / 2 > 0.3 {
                var teeth = Path()
                teeth.move(to: right)
                teeth.addQuadCurve(to: left, control: control(y))
                teeth.addQuadCurve(to: right, control: control(y + min(0.12, face.mouthOpen * 0.3)))
                teeth.closeSubpath()
                inMouth.fill(teeth, with: .color(.white))
            } else if face.mouthOpen > 0.35 {
                inMouth.fill(oval(0, bottom, 0.2, 0.12), with: .color(Color(red: 0.8, green: 0.42, blue: 0.42)))
            }
        } else {
            var seam = Path()
            seam.move(to: right)
            seam.addQuadCurve(to: left, control: control(y + 0.015))
            context.stroke(seam, with: .color(ink.opacity(0.75)), style: line(0.026))
        }

        guard handles else { return }
        for handle in FaceHandle.allCases {
            let at = on(layout.point(handle)), r: CGFloat = handle == active ? 8 : 5.5
            let dot = Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2))
            if handle == active {
                context.fill(Path(ellipseIn: CGRect(x: at.x - 13, y: at.y - 13, width: 26, height: 26)), with: .color(.accentColor.opacity(0.3)))
            }
            context.fill(dot, with: .color(.white))
            context.stroke(dot, with: .color(.accentColor), lineWidth: 2)
        }
    }
}

/// The Face tab of "Edit What's Sent": drag the drawn face or use the sliders. Anything set here goes as words
/// instead of the photo's own expression.
struct FaceTab: View {
    let referenceID: UUID
    @Environment(AnalysisController.self) private var controller
    @AppStorage("facePairedSides") private var paired = true
    @State private var undo: [FaceExpression?] = []
    @State private var drag: (handle: FaceHandle, start: FaceExpression)?
    @State private var hovered: FaceHandle?
    @State private var isReading = false
    @State private var message: String?
    @State private var naming = false
    @State private var name = ""
    @State private var crop: CGImage?
    @FocusState private var moodFocused: Bool

    private var index: Int? { controller.references.firstIndex { $0.id == referenceID } }
    private var chosen: FaceExpression? { index.flatMap { controller.references[$0].expression } }
    private var face: FaceExpression { chosen ?? FaceExpression() }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                board
                ScrollView { sliders.padding(.trailing, 12).padding(.vertical, 2) }
                    .frame(width: 236)
            }
            .frame(maxHeight: .infinity)

            Text(chosen == nil ? "Nothing shaped yet: the photo's own expression is used when Expression is picked." : face.sentence)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .textSelection(.enabled)
                .help(face.sentence)
            bar
        }
        .task(id: referenceID) { crop = await headCrop(maxSide: 400) }
        .alert("Save Expression", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Save") { ExpressionStore.shared.save(face, name: name) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It shows up in the Expressions menu. The same name replaces the old one.")
        }
    }

    // MARK: The drawn face

    private var board: some View {
        GeometryReader { proxy in
            FaceDrawing(face: face, handles: true, active: drag?.handle ?? hovered)
                .contentShape(Rectangle())
                .gesture(dragGesture(size: proxy.size))
                .onContinuousHover { phase in
                    guard drag == nil else { return }
                    if case .active(let at) = phase { hovered = handle(near: at, size: proxy.size) } else { hovered = nil }
                }
                .overlay(alignment: .top) {
                    if let shown = drag?.handle ?? hovered {
                        Text(shown.title)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .glassEffect(.regular, in: .capsule)
                            .padding(8)
                            .allowsHitTesting(false)
                    }
                }
        }
        .overlay(alignment: .bottomLeading) {
            if let crop {
                Image(decorative: crop, scale: 1)
                    .resizable().scaledToFit()
                    .frame(maxWidth: 84, maxHeight: 84)
                    .clipShape(.rect(cornerRadius: 10))
                    .padding(10)
                    .help("The face in the image, to compare with")
                    .allowsHitTesting(false)
            }
        }
        .frame(minWidth: 220)
        .background(.quaternary.opacity(0.3), in: .rect(cornerRadius: 12))
    }

    private func handle(near at: CGPoint, size: CGSize) -> FaceHandle? {
        let layout = FaceLayout(face: face)
        func distance(_ h: FaceHandle) -> CGFloat {
            let p = FaceDrawing.spot(layout.point(h), in: size)
            return hypot(p.x - at.x, p.y - at.y)
        }
        return FaceHandle.allCases.min { distance($0) < distance($1) }.flatMap { distance($0) < 18 ? $0 : nil }
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                if drag == nil, let found = handle(near: value.startLocation, size: size) {
                    remember()
                    moodFocused = false
                    drag = (found, face)
                }
                guard let drag else { return }
                let unit = FaceDrawing.scale(size)
                // ⌥ moves one side when both move together, and the other way round.
                let both = NSEvent.modifierFlags.contains(.option) ? !paired : paired
                set(FaceLayout(face: drag.start).dragged(
                    drag.handle, by: CGSize(width: value.translation.width / unit, height: value.translation.height / unit), paired: both))
            }
            .onEnded { _ in drag = nil }
    }

    // MARK: Sliders

    private var sliders: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Mood", text: Binding(get: { face.mood }, set: { new in change { $0.mood = new } }),
                      prompt: Text("Mood, e.g. quietly amused"))
                .textFieldStyle(.roundedBorder)
                .focused($moodFocused)
                .onChange(of: moodFocused) { if moodFocused { remember() } }
            Toggle("Move both sides together", isOn: $paired)
                .toggleStyle(.checkbox)
                .help("Hold ⌥ while dragging for the opposite")
            pair("Eyebrows", "Low", "High", \.browLeft, \.browRight)
            slider("Frown", "Smooth", "Furrowed", \.frown, 0...1)
            pair("Eyes", "Closed", "Wide", \.eyeLeft, \.eyeRight)
            pair("Mouth corners", "Down", "Up", \.mouthLeft, \.mouthRight)
            slider("Mouth", "Closed", "Open", \.mouthOpen, 0...1)
            slider("Lips", "Pressed", "Pushed out", \.lips)
            Divider()
            slider("Gaze, sideways", "Left", "Right", \.gazeX)
            slider("Gaze, up and down", "Down", "Up", \.gazeY)
            slider("Head turn", "Left", "Right", \.headTurn)
            slider("Head tilt", "Left", "Right", \.headTilt)
            slider("Chin", "Down", "Up", \.headNod)
            Text("Gaze and head: left and right in the picture.")
                .font(.caption).foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder
    private func pair(_ title: String, _ low: String, _ high: String,
                      _ left: WritableKeyPath<FaceExpression, Double>, _ right: WritableKeyPath<FaceExpression, Double>) -> some View {
        if paired {
            slider(title, low, high, left, also: right)
        } else {
            slider("\(title), their left", low, high, left)
            slider("\(title), their right", low, high, right)
        }
    }

    private func slider(_ title: String, _ low: String, _ high: String, _ key: WritableKeyPath<FaceExpression, Double>,
                        _ range: ClosedRange<Double> = -1...1, also other: WritableKeyPath<FaceExpression, Double>? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption.weight(.semibold))
            Slider(value: Binding(get: { face[keyPath: key] }, set: { new in
                // The middle is easy to hit.
                let value = abs(new) < 0.05 ? 0 : new
                change {
                    $0[keyPath: key] = value
                    if let other { $0[keyPath: other] = value }
                }
            }), in: range) {
                Text(title)
            } minimumValueLabel: {
                Text(low).font(.caption2).foregroundStyle(.secondary)
            } maximumValueLabel: {
                Text(high).font(.caption2).foregroundStyle(.secondary)
            } onEditingChanged: { if $0 { remember() } }
            .labelsHidden()
            .controlSize(.small)
        }
    }

    // MARK: Buttons

    private var bar: some View {
        HStack(spacing: 8) {
            Menu {
                Section("Start From") {
                    ForEach(FaceExpression.starters) { preset in Button(preset.name) { start(from: preset.face) } }
                }
                if !ExpressionStore.shared.saved.isEmpty {
                    Section("Yours") {
                        ForEach(ExpressionStore.shared.saved) { preset in Button(preset.name) { start(from: preset.face) } }
                    }
                }
                Divider()
                Button("Save This Expression…") { name = ""; naming = true }
                if !ExpressionStore.shared.saved.isEmpty {
                    Menu("Delete") {
                        ForEach(ExpressionStore.shared.saved) { preset in
                            Button(preset.name, role: .destructive) { ExpressionStore.shared.delete(preset.id) }
                        }
                    }
                }
            } label: {
                Label("Expressions", systemImage: "face.smiling")
            }
            .menuStyle(.button)
            .fixedSize()
            Button { read() } label: { Label("Read from Image", systemImage: "wand.and.sparkles") }
                .disabled(isReading)
                .help("A starting point from the face in the image, read on this Mac: eyes, mouth, head tilt and turn. Set brows, gaze and mood yourself.")
            if isReading { ProgressView().controlSize(.small) }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            Spacer(minLength: 0)
            Button("Undo") { if let last = undo.popLast() { store(last) } }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(undo.isEmpty || moodFocused)
            Button("Clear") { remember(); store(nil) }
                .disabled(chosen == nil)
                .help("Forget this and use the photo's own expression again")
        }
        .buttonStyle(.glass)
    }

    // MARK: Changes

    private func remember() {
        undo.append(chosen)
        message = nil
    }

    private func change(_ edit: (inout FaceExpression) -> Void) {
        var new = face
        edit(&new)
        set(new)
    }

    private func set(_ new: FaceExpression) {
        guard new != chosen else { return }
        store(new)
    }

    private func store(_ new: FaceExpression?) {
        controller.setExpression(new, on: referenceID)
    }

    /// Starting points change the face; where the head and eyes point is part of them.
    private func start(from preset: FaceExpression) {
        remember()
        set(preset)
    }

    private func headCrop(maxSide: Double) async -> CGImage? {
        guard let index, let archive = controller.referenceImages[referenceID]?.archive,
              let rect = controller.references[index].headCrop else { return nil }
        return await Task.detached(priority: .userInitiated) {
            ReferencePayload.covered(archive: archive, strokes: []).flatMap { ReferencePayload.crop($0, rect, maxSide: maxSide) }
        }.value
    }

    private func read() {
        guard let archive = controller.referenceImages[referenceID]?.archive else { return }
        let person = index.map { controller.references[$0].activePersonID }
        isReading = true
        message = nil
        Task {
            defer { isReading = false }
            do {
                var image = await headCrop(maxSide: 2048)
                if image == nil { image = FaceMeasure.cgImage(from: archive) }
                guard let image else { throw FaceMeasure.Problem.unreadable }
                let found = try await ExpressionReader.read(image)
                // Someone else was picked meanwhile.
                guard person == index.map({ controller.references[$0].activePersonID }) else { return }
                remember()
                set(found)
                message = "Read from the image. Set brows, gaze and mood yourself."
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
