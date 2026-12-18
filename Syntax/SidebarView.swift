import SwiftUI

/// Barre latérale : conversations (recherche, épingles, renommer, supprimer), mémoire, corbeille.
struct SidebarView: View {
    @ObservedObject var vm: ChatViewModel
    let onClose: () -> Void
    let onMemory: () -> Void
    let onTrash: () -> Void

    @State private var search = ""
    @State private var renaming: ServerConversation?
    @State private var renameText = ""

    private var filtered: [ServerConversation] {
        search.isEmpty ? vm.conversations
            : vm.conversations.filter { $0.title.localizedCaseInsensitiveContains(search) }
    }
    private var pinnedList: [ServerConversation] { filtered.filter { $0.pinned } }
    private var recentList: [ServerConversation] { filtered.filter { !$0.pinned } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("$ historique").font(Term.mono(16)).foregroundColor(Term.accent)
                Spacer()
                Button {
                    vm.newChat()
                    onClose()
                } label: {
                    Image(systemName: "square.and.pencil").foregroundColor(Term.text)
                }
            }

            TextField("rechercher…", text: $search)
                .font(Term.mono(14))
                .foregroundColor(Term.text)
                .padding(10)
                .background(Term.background)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Term.border, lineWidth: 1))

            List {
                if !pinnedList.isEmpty {
                    Section {
                        ForEach(pinnedList) { row($0) }
                    } header: {
                        Text("Épinglées").font(Term.mono(11)).foregroundColor(Term.muted)
                    }
                }
                Section {
                    ForEach(recentList) { row($0) }
                } header: {
                    Text("Récentes").font(Term.mono(11)).foregroundColor(Term.muted)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)

            HStack {
                Button("Mémoire", action: onMemory)
                Spacer()
                Button("Corbeille", action: onTrash)
            }
            .font(Term.mono(14))
            .foregroundColor(Term.accent)
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Term.panel.ignoresSafeArea())
        .alert("Renommer", isPresented: Binding(
            get: { renaming != nil },
            set: { if !$0 { renaming = nil } }
        )) {
            TextField("Titre", text: $renameText)
            Button("OK") {
                if let r = renaming { Task { await vm.rename(r, to: renameText) } }
                renaming = nil
            }
            Button("Annuler", role: .cancel) { renaming = nil }
        }
    }

    @ViewBuilder
    private func row(_ c: ServerConversation) -> some View {
        Button {
            Task {
                await vm.open(c)
                onClose()
            }
        } label: {
            HStack(spacing: 6) {
                if c.pinned {
                    Image(systemName: "pin.fill").font(.system(size: 10)).foregroundColor(Term.accent)
                }
                Text(c.title)
                    .font(Term.mono(14))
                    .foregroundColor(c.id == vm.currentID ? Term.accent : Term.text)
                    .lineLimit(1)
                Spacer()
            }
        }
        .listRowBackground(Term.panel)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                Task { await vm.delete(c) }
            } label: {
                Label("Supprimer", systemImage: "trash")
            }
            Button {
                Task { await vm.togglePin(c) }
            } label: {
                Label(c.pinned ? "Désépingler" : "Épingler", systemImage: "pin")
            }
            .tint(Term.accent)
        }
        .contextMenu {
            Button("Renommer") {
                renameText = c.title
                renaming = c
            }
            Button(c.pinned ? "Désépingler" : "Épingler") { Task { await vm.togglePin(c) } }
            Button("Supprimer", role: .destructive) { Task { await vm.delete(c) } }
        }
    }
}
