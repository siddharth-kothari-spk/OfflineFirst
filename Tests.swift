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

        try await testRetryWithNewVisit(in: dir)
    }

    static func testRetryWithNewVisit(in dir: URL) async throws {
        let file = dir.appending(path: "queue")
        let log = VisitLog(file: file)
        let first = Visit(id: UUID(), date: .distantPast, shop: "A", outcome: "Closed",
                          note: "", photo: Data([1, 2, 3]))
        let second = Visit(id: UUID(), date: .now, shop: "B", outcome: "Follow up", note: "")
        try log.add(first)
        var attempts = 0
        for _ in 0..<2 {
            await log.sync { _ in
                attempts += 1
                throw URLError(.timedOut)
            }
        }
        precondition(attempts == 2 && !log.visits[0].synced)
        await log.sync { visit in
            precondition(visit.id == first.id)
            // Simulate another save while the request is in flight.
            try log.add(second)
            await log.sync { _ in fatalError("Overlapping sync") }
        }
        let reopened = VisitLog(file: file)
        precondition(reopened.visits.map(\.synced) == [false, true])
        precondition(reopened.visits.last?.photo == first.photo)
        var sent: [UUID] = []
        await reopened.sync { sent.append($0.id) }
        precondition(sent == [second.id])
        precondition(VisitLog(file: file).visits.allSatisfy(\.synced))
        print("PASS repeated failures, overlapping retry and new save during delivery")
    }
}
