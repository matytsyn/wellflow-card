import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: WidgetModel
    var dismiss: () -> Void
    @State private var storage = KeyStorage.current
    @State private var input = ""
    @State private var error: String?
    @State private var connection: Task<Void, Never>?
    @State private var confirmDisconnect = false
    @FocusState private var inputFocused: Bool

    private var emptyInput: Bool { input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var movingKey: Bool { model.hasStoredKey && storage != model.storage && emptyInput }
    private var busy: Bool { connection != nil || model.loadingKey }
    private var actionTitle: String {
        if movingKey { return "Перенести ключ" }
        return model.hasStoredKey ? "Заменить ключ" : "Подключить"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                Text(model.connected ? "Аккаунт подключён" : "Подключить Wellflow")
                    .font(Brand.font(23, "Bold")).foregroundStyle(.white)
                Text("Скопируйте API-ключ из кабинета Wellflow, раздел «API-ключи».")
                    .font(Brand.font(12)).foregroundStyle(Color.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 7) {
                Picker("Где хранить API-ключ", selection: $storage) {
                    Text("Связка ключей").tag(KeyStorage.keychain)
                    Text("Файл на Mac").tag(KeyStorage.file)
                }
                .pickerStyle(.segmented).labelsHidden().disabled(busy)
                .onChange(of: storage) { _, _ in error = nil }
                Text(storage == .file
                     ? "Ключ хранится без шифрования. Его могут прочитать другие приложения с доступом к файлу. После обновлений пароль Mac не потребуется."
                     : "Ключ защищает macOS. После обновления Wellflow система может снова запросить пароль Mac.")
                    .font(Brand.font(12)).foregroundStyle(storage == .file ? Color.orange : Brand.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if movingKey {
                    Text("Wellflow удалит прежнюю копию после переноса. Для доступа к «Связке ключей» macOS может запросить пароль один раз.")
                        .font(Brand.font(12)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                }
            }
            SecureField(model.connected ? "Новый ключ wf_…" : "Ключ wf_…", text: $input)
                .textFieldStyle(.roundedBorder).focused($inputFocused).disabled(busy)
                .onSubmit(connect).accessibilityLabel("API-ключ Wellflow")
                .onChange(of: input) { _, _ in error = nil }

            if let issue = error ?? (movingKey && model.needsKeychainAccess ? nil : model.issue) {
                Text(issue).font(Brand.font(11)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.needsKeychainAccess && !movingKey {
                Button("Восстановить доступ к ключу") {
                    error = nil
                    model.start(allowKeychainPrompt: true, onConnected: dismiss)
                }
                    .disabled(busy)
            }
            HStack(spacing: 10) {
                Link("Кабинет Wellflow ↗", destination: URL(string: "https://wellflow.dev/dashboard/")!)
                    .foregroundStyle(Brand.accent)
                Spacer()
                if connection != nil { ProgressView().controlSize(.small) }
                Button(actionTitle, action: connect)
                    .buttonStyle(.borderedProminent)
                    .disabled((!movingKey && emptyInput) || busy)
            }
            if model.connected {
                Button("Отключить аккаунт", role: .destructive) { confirmDisconnect = true }
                    .buttonStyle(.plain).foregroundStyle(Brand.muted).disabled(busy)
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
            Text(model.storage == .file ? "Wellflow удалит файл с API-ключом с этого Mac." : "Сохранённый API-ключ будет удалён из «Связки ключей».")
        }
    }

    private func connect() {
        guard !busy, movingKey || !emptyInput else { return }
        error = nil
        connection = Task {
            defer { connection = nil }
            do {
                if movingKey {
                    try await model.moveKey(to: storage)
                } else {
                    try await model.connect(input, storage: storage)
                }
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
