import Foundation

enum KeyStorage: String {
    case keychain, file

    private static let preference = "apiKeyStorage"
    static var current: KeyStorage {
        UserDefaults.standard.string(forKey: preference).flatMap(KeyStorage.init) ?? .keychain
    }

    func read(allowPrompt: Bool) throws -> String? {
        switch self {
        case .keychain: return try Keychain.read(allowPrompt: allowPrompt)
        case .file: return try KeyFile.read()
        }
    }

    private func save(_ key: String) throws {
        switch self {
        case .keychain: try Keychain.save(key)
        case .file: try KeyFile.save(key)
        }
    }

    func remove() throws {
        switch self {
        case .keychain: try Keychain.remove()
        case .file: try KeyFile.remove()
        }
    }

    func store(_ key: String, replacing source: KeyStorage?) throws {
        if let source, source != self {
            // A previous transfer may have stopped between writing and deleting.
            if let existing = try read(allowPrompt: true) {
                guard existing == key else { throw StorageError.conflict }
                try source.remove()
            } else {
                try save(key)
                do {
                    guard try read(allowPrompt: true) == key else { throw StorageError.verification }
                    try source.remove()
                } catch {
                    do { try remove() }
                    catch { throw StorageError.cleanup }
                    throw error
                }
            }
        } else {
            try save(key)
        }
        UserDefaults.standard.set(rawValue, forKey: Self.preference)
    }
}

enum StorageError: LocalizedError {
    case file, conflict, verification, cleanup, missing

    var errorDescription: String? {
        switch self {
        case .file: return "Проверьте права доступа к файлу ключа в папке Application Support/Wellflow."
        case .conflict: return "В выбранном хранилище уже есть ключ. Перенос отменён."
        case .verification: return "Не удалось проверить копию ключа. Исходный ключ сохранён."
        case .cleanup: return "Перенос прерван. Ключ мог остаться в обоих хранилищах."
        case .missing: return "Сохранённый ключ не найден. Введите API-ключ заново."
        }
    }
}

private enum KeyFile {
    private static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "Wellflow", directoryHint: .isDirectory)
    }
    private static var file: URL { directory.appending(path: "api-key") }

    static func read() throws -> String? {
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        if descriptor == -1 && errno == ENOENT { return nil }
        guard descriptor >= 0 else { throw StorageError.file }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_uid == geteuid(),
              info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o077 == 0,
              let data = try? handle.readToEnd(), let key = String(data: data, encoding: .utf8),
              key.hasPrefix("wf_"), key.count > 3 else { throw StorageError.file }
        return key
    }

    static func save(_ key: String) throws {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            var info = stat()
            guard lstat(directory.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                  info.st_uid == geteuid(), chmod(directory.path, 0o700) == 0 else { throw StorageError.file }
            var path = Array(directory.appending(path: ".api-key.XXXXXX").path.utf8CString)
            let descriptor = mkstemp(&path)
            guard descriptor >= 0 else { throw StorageError.file }
            let temporary = String(cString: path)
            defer { unlink(temporary) }
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            try handle.write(contentsOf: Data(key.utf8))
            try handle.close()
            guard rename(temporary, file.path) == 0 else { throw StorageError.file }
        } catch { throw StorageError.file }
    }

    static func remove() throws {
        guard unlink(file.path) == 0 || errno == ENOENT else { throw StorageError.file }
    }
}
