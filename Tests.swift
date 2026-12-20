import Foundation

@main @MainActor
struct Tests {
    static func main() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "visits")
        let endpoint = dir.appending(path: "server")
        let visit = Visit(id: UUID(), date: .distantPast, shop: "Test", outcome: "Closed", note: "Return")
        let log = VisitLog(file: file)
        try log.add(visit)
        await log.sync { try await deliver($0, to: endpoint, offline: true) }
        let reopened = VisitLog(file: file)
        precondition(reopened.visits.first?.synced == false)
        precondition(reopened.visits.first?.id == visit.id)
        print("PASS offline restart")
        try await deliver(visit, to: endpoint, offline: false)
        await reopened.sync { try await deliver($0, to: endpoint, offline: false) }
        let files = try FileManager.default.contentsOfDirectory(atPath: endpoint.path)
        precondition(files.count == 1)
        let synced = VisitLog(file: file)
        precondition(synced.visits.first?.synced == true)
        await synced.sync { _ in fatalError("Resent synced visit") }
        print("PASS retry and duplicate delivery")
        try Data("broken".utf8).write(to: file)
        let damaged = VisitLog(file: file)
        do { try damaged.add(visit); fatalError("Overwrote damaged storage") }
        catch { precondition(damaged.blocked) }
        print("PASS corrupt file protection")
    }
}
