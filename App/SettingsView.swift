import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: WidgetModel
    var dismiss: () -> Void
    @State private var input = ""
    @State private var error: String?
    @State private var connection: Task<Void, Never>?
    @State private var confirmDisconnect = false
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                Text(model.connected ? "Аккаунт подключён" : "Подключить Wellflow")
                    .font(Brand.font(23, "Bold")).foregroundStyle(.white)
                Text("Скопируйте API-ключ из кабинета Wellflow, раздел «API-ключи».")
                    .font(Brand.font(12)).foregroundStyle(Color.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
            SecureField(model.connected ? "Новый ключ wf_…" : "Ключ wf_…", text: $input)
                .textFieldStyle(.roundedBorder).focused($inputFocused).disabled(connection != nil || model.loadingKey)
                .onSubmit(connect).accessibilityLabel("API-ключ Wellflow")
                .onChange(of: input) { _, _ in error = nil }

            if let issue = error ?? model.issue {
                Text(issue).font(Brand.font(11)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.needsKeychainAccess {
                Button("Восстановить доступ к ключу") {
                    error = nil
                    model.start(allowKeychainPrompt: true, onConnected: dismiss)
                }
                    .disabled(model.loadingKey || connection != nil)
            }
            HStack(spacing: 10) {
                Link("Кабинет Wellflow ↗", destination: URL(string: "https://wellflow.dev/dashboard/")!)
                    .foregroundStyle(Brand.accent)
                Spacer()
                if connection != nil { ProgressView().controlSize(.small) }
                Button(model.connected ? "Заменить ключ" : "Подключить", action: connect)
                    .buttonStyle(.borderedProminent)
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || connection != nil || model.loadingKey)
            }
            if model.connected {
                Button("Отключить аккаунт", role: .destructive) { confirmDisconnect = true }
                    .buttonStyle(.plain).foregroundStyle(Brand.muted)
            }
        }
        .padding(23).frame(width: 382, alignment: .leading)
        .background(Brand.background).preferredColorScheme(.dark)
        .onAppear { inputFocused = true }
        .onDisappear { connection?.cancel() }
        .alert("Отключить аккаунт?", isPresented: $confirmDisconnect) {
            Button("Отключить", role: .destructive) {
                connection?.cancel()
                do { try model.disconnect() }
                catch { self.error = error.localizedDescription }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Сохранённый API-ключ будет удалён из «Связки ключей».")
        }
    }

    private func connect() {
        guard connection == nil, !model.loadingKey,
              !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        error = nil
        connection = Task {
            defer { connection = nil }
            do {
                try await model.connect(input)
                input = ""
                dismiss()
            } catch let problem {
                guard !Task.isCancelled else { return }
                error = problem is URLError
                    ? "Нет связи с Wellflow. Проверьте подключение к интернету."
                    : problem.localizedDescription
            }
        }
    }
}
