import Foundation
import Observation

struct Visit: Codable, Identifiable {
    let id: UUID
    let date: Date
    let shop: String
    let outcome: String
    let note: String
    var synced = false
    var photo: Data? = nil
}

@MainActor @Observable
final class VisitLog {
    private let file: URL
    private(set) var visits: [Visit] = []
    private(set) var blocked = false
    private var syncing = false
    var error: String?

    init(file: URL) {
        self.file = file
        do {
            visits = try JSONDecoder().decode([Visit].self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            // First launch
        } catch {
            blocked = true
            self.error = error.localizedDescription
        }
    }

    func add(_ visit: Visit) throws {
        try commit([visit] + visits)
    }

    private func commit(_ next: [Visit]) throws {
        guard !blocked else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: file, options: .atomic)
        visits = next
    }

    func sync(send: (Visit) async throws -> Void) async {
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        for visit in visits where !visit.synced {
            guard !Task.isCancelled else { return }
            do { try await send(visit) }
            catch { return } // Stub failures affect the entire connection.
            var next = visits
            guard let index = next.firstIndex(where: { $0.id == visit.id }) else { continue }
            next[index].synced = true
            do { try commit(next) }
            catch {
                self.error = error.localizedDescription
                return
            }
        }
    }
}

// Original file-based delivery stub, kept for reference.
// The delay simulates network latency. Offline attempts throw before writing,
// so VisitLog.sync leaves the visit pending. Online attempts atomically write
// the entire Visit, including its local sync flag, to a file named by UUID.
// The active VisitAPI.mock instead handles a PUT request, stores only the
// upload payload and returns an HTTP status for VisitAPI.upload to check.
//
// // A repeated delivery replaces the same receipt, even after a restart.
// func deliver(_ visit: Visit, to directory: URL, offline: Bool) async throws {
//     try await Task.sleep(for: .milliseconds(350))
//     guard !offline else { throw URLError(.notConnectedToInternet) }
//     try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
//     try JSONEncoder().encode(visit).write(to: directory.appending(path: visit.id.uuidString), options: .atomic)
// }
