import AppKit
import Combine
import Foundation
import WidgetKit

@MainActor
final class WidgetModel: ObservableObject {
    @Published private(set) var balance: Decimal?
    @Published private(set) var spending: Decimal?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var issue: String?
    @Published private(set) var updating = false
    @Published private(set) var connected = false
    @Published private(set) var loadingKey = false
    @Published private(set) var needsKeychainAccess = false
    @Published private(set) var storage = KeyStorage.current
    private var storageReadFailed = false
    var hasStoredKey: Bool { connected || storageReadFailed }

    private var key: String?
    private var spendingDay: Date?
    private var task: Task<Void, Never>?
    private var updateID = UUID()
    private var publishedSnapshot: WidgetSnapshot?

    func start(allowKeychainPrompt: Bool = false, onConnected: (() -> Void)? = nil) {
        guard !loadingKey, key == nil else { return }
        loadingKey = true
        let originalUpdateID = updateID
        let storage = self.storage
        let readKey = Task.detached { try storage.read(allowPrompt: allowKeychainPrompt) }
        Task {
            let result = await readKey.result
            loadingKey = false
            guard originalUpdateID == updateID else { return }
            switch result {
            case .success(let storedKey):
                storageReadFailed = false
                needsKeychainAccess = false
                issue = nil
                guard let storedKey else {
                    publishSnapshot()
                    return
                }
                key = storedKey
                connected = true
                if let cached = try? WidgetSnapshot.load(), cached.connected {
                    balance = cached.balance
                    spending = cached.spending(on: .now)
                    spendingDay = spending == nil ? nil : cached.day
                    lastUpdated = cached.asOf
                }
                refresh()
                onConnected?()
            case .failure(let error):
                storageReadFailed = true
                needsKeychainAccess = (error as? Keychain.Failure)?.requiresInteraction == true
                issue = error.localizedDescription
            }
        }
    }

    func connect(_ input: String, storage destination: KeyStorage) async throws {
        let candidate = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard candidate.hasPrefix("wf_"), candidate.count > 3,
              candidate.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil else {
            throw InputError.invalidKey
        }
        let verifiedBalance = try await WellflowAPI(apiKey: candidate).balance()
        try Task.checkCancellation()
        try destination.store(candidate, replacing: hasStoredKey ? storage : nil)
        storage = destination
        setKey(candidate, verifiedBalance: verifiedBalance)
    }

    func moveKey(to destination: KeyStorage) async throws {
        guard !loadingKey, destination != storage else { return }
        loadingKey = true
        defer { loadingKey = false }
        let source = storage
        let stored = try await Task.detached { try source.read(allowPrompt: true) }.value
        try Task.checkCancellation()
        guard let stored else { throw StorageError.missing }
        try destination.store(stored, replacing: source)
        storage = destination
        if !connected { setKey(stored) }
    }

    func disconnect() throws {
        try storage.remove()
        setKey(nil)
    }

    private func setKey(_ key: String?, verifiedBalance: Decimal? = nil) {
        task?.cancel()
        updateID = UUID()
        self.key = key
        storageReadFailed = false
        connected = key != nil
        balance = verifiedBalance
        spending = nil
        lastUpdated = nil
        spendingDay = nil
        issue = nil
        needsKeychainAccess = false
        updating = false
        publishSnapshot()
        refresh(verifiedBalance: verifiedBalance)
    }

    func refresh(verifiedBalance: Decimal? = nil) {
        guard let key else { return }
        let now = Date()
        let start = Calendar.autoupdatingCurrent.startOfDay(for: now)
        if start != spendingDay {
            spending = nil
            spendingDay = nil
            publishSnapshot()
        }
        if updating { return }
        updating = true
        let id = UUID()
        updateID = id
        let api = WellflowAPI(apiKey: key)
        task = Task { [weak self] in
            async let balance = Self.fetchBalance(api, verified: verifiedBalance)
            async let spending = Self.fetchSpending(api, from: start, through: now)
            let results = await (balance, spending)
            guard let self, !Task.isCancelled, self.updateID == id else { return }
            self.updating = false
            if case .success(let amount) = results.0 { self.balance = amount }
            guard start == Calendar.autoupdatingCurrent.startOfDay(for: Date()) else {
                self.refresh()
                return
            }
            if case .success(let amount) = results.1 {
                self.spending = amount
                self.spendingDay = start
            }
            let problems = [results.0, results.1].compactMap { result -> String? in
                guard case .failure(let error) = result else { return nil }
                if error is URLError { return "Нет связи с Wellflow. Проверьте подключение к интернету." }
                return error.localizedDescription
            }
            self.issue = problems.first
            if problems.isEmpty { self.lastUpdated = now }
            self.publishSnapshot()
        }
    }

    private func publishSnapshot() {
        let snapshot = WidgetSnapshot(connected: connected, balance: balance, spending: spending,
                                      day: spendingDay, asOf: lastUpdated, needsAttention: issue != nil)
        guard snapshot != publishedSnapshot else { return }
        do {
            try snapshot.save()
            publishedSnapshot = snapshot
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.kind)
        } catch {
            NSLog("Wellflow snapshot: %@", error.localizedDescription)
        }
    }

    private nonisolated static func fetchBalance(_ api: WellflowAPI, verified: Decimal?) async -> Result<Decimal, Error> {
        if let verified { return .success(verified) }
        do { return .success(try await api.balance()) }
        catch { return .failure(error) }
    }

    private nonisolated static func fetchSpending(_ api: WellflowAPI, from start: Date, through end: Date) async -> Result<Decimal, Error> {
        do { return .success(try await api.spending(from: start, through: end)) }
        catch { return .failure(error) }
    }

    private enum InputError: LocalizedError {
        case invalidKey
        var errorDescription: String? { "Введите API-ключ Wellflow, который начинается с wf_." }
    }
}
