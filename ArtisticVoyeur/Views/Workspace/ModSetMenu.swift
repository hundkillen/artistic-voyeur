import SwiftUI

/// The set picker in the Quick Mods header: Everything or one of your sets, plus New, Rename and Delete.
/// A new set starts empty; while it's chosen, every mod you make joins it.
struct ModSetMenu: View {
    @Environment(ModStore.self) private var mods
    @Environment(AnalysisController.self) private var controller
    @State private var naming: Naming?
    @State private var nameText = ""
    @State private var deleting: ModSet?

    private enum Naming: Identifiable {
        case new, rename(ModSet)
        var id: String {
            switch self {
            case .new: "new"
            case .rename(let set): set.id.uuidString
            }
        }
    }

    var body: some View {
        Menu {
            Picker("Set", selection: Binding(get: { mods.selectedSetID }, set: { id in withAnimation(.snappy) { mods.selectSet(id) } })) {
                Label("Everything", systemImage: "square.grid.3x3").tag(ModSet.ID?.none)
                if !mods.sets.isEmpty { Divider() }
                ForEach(mods.sets) { set in
                    Text("\(set.name)  (\(set.modIDs.count { mods.index(of: $0) != nil }))").tag(Optional(set.id))
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button("New Set…", systemImage: "plus") { startNaming(.new) }
            if let set = mods.selectedSet {
                Button("Add Stacked Mods to \(set.name)", systemImage: "square.stack.3d.up") {
                    mods.add(mods.stack, toSet: set.id)
                }
                .disabled(mods.stack.isEmpty)
                Button("Rename \(set.name)…", systemImage: "pencil") { startNaming(.rename(set)) }
                Button("Delete \(set.name)…", systemImage: "trash", role: .destructive) { deleting = set }
            }
        } label: {
            Label(mods.selectedSet?.name ?? "All Mods", systemImage: mods.selectedSet == nil ? "square.grid.3x3" : "rectangle.stack")
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .controlSize(.small)
        .fixedSize()
        .help("Sets: show only the mods for one kind of work (Fashion, Artsy…). New mods join the chosen set.")
        .alert(namingTitle, isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Name", text: $nameText)
            Button(namingButton) { commitName() }
                .keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) { naming = nil }
        } message: {
            if case .new = naming {
                Text("The set starts empty. While it's chosen, mods you make are added to it; add existing ones with right-click → Sets.")
            }
        }
        .confirmationDialog(
            "Delete the set “\(deleting?.name ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { set in
            let members = mods.setMembers(set.id)
            Button("Keep Mods") { delete(set, .keepMods) }
                .keyboardShortcut(.defaultAction)
            if !members.onlyHere.isEmpty {
                Button("Delete \(members.onlyHere.count) Mods Only in This Set", role: .destructive) { delete(set, .deleteOnlyInThisSet) }
            }
            if !members.shared.isEmpty {
                Button("Delete All \(members.onlyHere.count + members.shared.count) Mods Everywhere", role: .destructive) { delete(set, .deleteEverywhere) }
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { set in
            let members = mods.setMembers(set.id)
            Text(deleteMessage(onlyHere: members.onlyHere.count, shared: members.shared.count))
        }
    }

    private var namingTitle: String {
        switch naming {
        case .new: "New Set"
        case .rename(let set): "Rename “\(set.name)”"
        case nil: ""
        }
    }

    private var namingButton: String {
        if case .new = naming { return "Create" }
        return "Rename"
    }

    private func startNaming(_ what: Naming) {
        if case .rename(let set) = what { nameText = set.name } else { nameText = "" }
        naming = what
    }

    private func commitName() {
        switch naming {
        case .new: withAnimation(.snappy) { _ = mods.addSet(named: nameText) }
        case .rename(let set): mods.renameSet(set.id, to: nameText)
        case nil: break
        }
        naming = nil
    }

    private func delete(_ set: ModSet, _ deletion: ModStore.SetDeletion) {
        let name = set.name
        let count = withAnimation(.snappy) { mods.deleteSet(set.id, mods: deletion) }
        deleting = nil
        controller.showToast(.init(message: count == 0 ? "Set “\(name)” deleted; its mods are kept" : "Set “\(name)” and \(count) mods deleted", entryID: nil))
    }

    private func deleteMessage(onlyHere: Int, shared: Int) -> String {
        var text = "Keep Mods deletes only the set; its mods stay in All Mods."
        if onlyHere > 0 {
            text += " \(onlyHere) of its mods are in no other set."
        }
        if shared > 0 {
            text += " \(shared) are also in other sets: Delete All Mods Everywhere removes them from those sets too."
        }
        if onlyHere + shared > 0 { text += " Deleted mods can't be brought back." }
        return text
    }
}
