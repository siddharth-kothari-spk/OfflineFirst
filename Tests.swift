import Foundation

@main @MainActor
struct Tests {
    static func main() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "visits")
        let endpoint = dir.appending(path: "server")
        let online = VisitAPI.mock(directory: endpoint, offline: false)
        let offline = VisitAPI.mock(directory: endpoint, offline: true)
        let visit = Visit(id: UUID(), date: .distantPast, shop: "Test", outcome: "Closed", note: "Return")
        let log = VisitLog(file: file)
        try log.add(visit)
        await log.sync { try await offline.upload($0) }
        let reopened = VisitLog(file: file)
        precondition(reopened.visits.first?.synced == false)
        precondition(reopened.visits.first?.id == visit.id)
        print("PASS offline restart")
        try await online.upload(visit)
        await reopened.sync { try await online.upload($0) }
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
        try await testUpload()
        try await testAcknowledgment(in: dir)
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

    static func testUpload() async throws {
        let visit = Visit(id: UUID(), date: Date(timeIntervalSince1970: 0), shop: "Corner",
                          outcome: "Closed", note: "Tomorrow", photo: Data([1, 2, 3]))
        var calls = 0
        let api = VisitAPI(baseURL: VisitAPI.mockURL) { request in
            calls += 1
            precondition(request.url?.absoluteString == "https://offlinefirst.invalid/v1/visits/\(visit.id)")
            precondition(request.httpMethod == "PUT")
            precondition(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
            let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: String]
            precondition(body == ["id": visit.id.uuidString, "shop": "Corner", "outcome": "Closed",
                                  "note": "Tomorrow", "date": "1970-01-01T00:00:00Z", "photo": "AQID"])
            return 201
        }
        try await api.upload(visit)
        precondition(calls == 1)
        print("PASS PUT route, headers and JSON including photo without local sync state")
    }

    static func testAcknowledgment(in dir: URL) async throws {
        let file = dir.appending(path: "http")
        let visit = Visit(id: UUID(), date: .now, shop: "Sample", outcome: "Closed", note: "")
        try VisitLog(file: file).add(visit)
        var urls: [URL] = []
        for status in [503, 429, 401, 422, 202, 200] {
            let api = VisitAPI(baseURL: VisitAPI.mockURL) { request in
                urls.append(request.url!)
                return status
            }
            let log = VisitLog(file: file)
            await log.sync { try await api.upload($0) }
            precondition(VisitLog(file: file).visits.first?.synced == (status == 200))
        }
        precondition(urls.count == 6 && Set(urls).count == 1)
        print("PASS unconfirmed uploads stay pending across restarts and retry the same URL")
    }
}
