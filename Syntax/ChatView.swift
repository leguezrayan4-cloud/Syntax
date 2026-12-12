import SwiftUI

struct ChatView: View {
    @StateObject private var store = ChatStore()
    @State private var input = ""
    @State private var showSettings = false
    @AppStorage("ollamaURL") private var ollamaURL = "http://100.96.88.93:11434"
    @AppStorage("ollamaModel") private var ollamaModel = "llama3.1"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(store.messages) { message in
                            bubble(message)
                        }
                        if store.busy {
                            ProgressView().tint(.yellow)
                        }
                        if let error = store.error {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.orange)
                        }
                    }
                    .padding()
                }

                HStack(spacing: 10) {
                    TextField("Écris ta question", text: $input, axis: .vertical)
                        .lineLimit(1...4)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.08)))
                    Button {
                        let text = input
                        input = ""
                        Task { await store.send(text) }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(.yellow)
                    }
                    .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || store.busy)
                }
                .padding()
            }
            .background(Color(red: 0.07, green: 0.07, blue: 0.12).ignoresSafeArea())
            .navigationTitle("Syntax")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Effacer") { store.reset() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                NavigationStack {
                    Form {
                        Section {
                            TextField("http://adresse:11434", text: $ollamaURL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField("llama3.1", text: $ollamaModel)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } header: {
                            Text("Ollama (sur ton PC)")
                        } footer: {
                            Text("Le modèle doit gérer les outils (llama3.1, qwen2.5, mistral-nemo…).")
                        }
                    }
                    .navigationTitle("Réglages")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Terminé") { showSettings = false }
                        }
                    }
                }
            }
        }
    }

    private func bubble(_ message: DisplayMessage) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }
            Text(message.text)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(message.role == .user ? Color.yellow.opacity(0.25) : Color.white.opacity(0.08))
                )
            if message.role == .assistant { Spacer(minLength: 40) }
        }
    }
}
