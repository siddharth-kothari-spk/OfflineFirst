import SwiftUI
import PhotosUI

@main
struct FieldApp: App {
    var body: some Scene {
        WindowGroup { TodayView().tint(.teal) }
    }
}

struct TodayView: View {
    @Environment(\.scenePhase) private var phase
    @AppStorage("offline") private var offline = false
    @State private var log = VisitLog(file: URL.applicationSupportDirectory.appending(path: "visits.json"))
    @State private var composing = false
    @State private var now = Date()

    var body: some View {
        let today = log.visits.filter { Calendar.current.isDate($0.date, inSameDayAs: now) }
        let pending = log.visits.filter { !$0.synced }.count
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(now, format: .dateTime.weekday(.wide).month().day()).font(.headline)
                        Text("\(today.count) visits today").font(.title.bold())
                        Label(offline ? "Demo offline · \(pending) pending" :
                                pending == 0 ? "All visits synced" : "\(pending) pending · Saved on phone",
                              systemImage: offline ? "wifi.slash" : "checkmark.shield")
                    }
                    .padding(.vertical, 8).foregroundStyle(.white)
                }.listRowBackground(Color(red: 0.03, green: 0.28, blue: 0.29))
                if log.blocked {
                    Text("Cannot read visits. Saving is disabled to protect your data.").foregroundStyle(.red)
                } else if today.isEmpty {
                    ContentUnavailableView("No visits yet", systemImage: "storefront",
                                           description: Text("Log your first stop, even without signal."))
                }
                ForEach(today) { visit in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(visit.shop).font(.headline)
                            Spacer()
                            Text(visit.date, style: .time).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(visit.outcome).font(.subheadline.bold())
                        if !visit.note.isEmpty { Text(visit.note).foregroundStyle(.secondary) }
                        if let data = visit.photo, let image = UIImage(data: data) {
                            Image(uiImage: image).resizable().scaledToFit()
                                .frame(maxHeight: 180).clipShape(.rect(cornerRadius: 12))
                                .accessibilityLabel("Shop front of \(visit.shop)")
                        }
                        Label(visit.synced ? "Synced" : "Pending sync",
                              systemImage: visit.synced ? "checkmark.circle.fill" : "clock")
                            .font(.caption.bold()).foregroundStyle(visit.synced ? Color.teal : .orange)
                    }.padding(.vertical, 5)
                }
            }
            .navigationTitle("Visit log")
            .toolbar {
                Menu {
                    Toggle("Simulate offline", isOn: $offline)
                    Button("Retry sync") { Task { await sync() } }
                } label: { Label("Sync settings", systemImage: "cloud") }
            }
            .safeAreaInset(edge: .bottom) {
                Button { composing = true } label: {
                    Label("Log visit", systemImage: "plus").font(.headline).frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).controlSize(.large).disabled(log.blocked)
                    .padding().background(.bar)
            }
            .sheet(isPresented: $composing) { VisitForm(log: log) }
            .alert("Storage issue", isPresented: Binding(get: { log.error != nil }, set: { _ in log.error = nil })) {
                Button("OK") {}
            } message: { Text(log.error ?? "") }
        }
        .task(id: "\(phase)-\(offline)-\(log.visits.count)") {
            while phase == .active && !Task.isCancelled {
                now = Date()
                await sync()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func sync() async {
        await log.sync { visit in
            // Original file-based delivery stub, kept for reference.
            // try await deliver(visit, to: URL.applicationSupportDirectory.appending(path: "stub"), offline: offline)
            let api = VisitAPI.mock(directory: URL.applicationSupportDirectory.appending(path: "stub"), offline: offline)
            try await api.upload(visit)
        }
    }
}

struct VisitForm: View {
    let log: VisitLog
    @Environment(\.dismiss) private var dismiss
    @State private var shop = ""
    @State private var outcome = "Order placed"
    @State private var note = ""
    @State private var error = ""
    @State private var selection: PhotosPickerItem?
    @State private var photo: Data?
    private var name: String { shop.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Shop") { TextField("Shop name", text: $shop) }
                Picker("Outcome", selection: $outcome) {
                    ForEach(["Order placed", "Follow up", "No order", "Closed"], id: \.self) { Text($0) }
                }.pickerStyle(.inline)
                Section("Note") { TextField("Optional details", text: $note, axis: .vertical).lineLimit(3...8) }
                Section("Shop front · Optional") {
                    if let photo, let image = UIImage(data: photo) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 200)
                            .accessibilityLabel("Selected shop front")
                        Button("Remove photo", role: .destructive) { self.photo = nil }
                    }
                    if selection != nil {
                        ProgressView("Preparing photo…")
                    } else {
                        PhotosPicker(selection: $selection, matching: .images) {
                            Label(photo == nil ? "Add photo" : "Replace photo", systemImage: "photo")
                        }
                    }
                }
                .task(id: selection) {
                    guard let item = selection else { return }
                    error = ""
                    do {
                        guard let bytes = try await item.loadTransferable(type: Data.self),
                              let jpeg = await shopJPEG(bytes) else { throw CocoaError(.fileReadCorruptFile) }
                        guard !Task.isCancelled else { return }
                        photo = jpeg
                    } catch {
                        guard !Task.isCancelled else { return }
                        self.error = "Couldn’t load photo. Choose an image stored on this phone."
                    }
                    selection = nil
                }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Log visit")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try log.add(Visit(id: UUID(), date: Date(), shop: name, outcome: outcome, note: note, photo: photo))
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }.disabled(name.isEmpty || selection != nil)
                }
            }
        }
    }
}

// Downsample before decoding and omit the original metadata, including GPS.
private func shopJPEG(_ bytes: Data) async -> Data? {
    guard let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 1024
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { return nil }
    return UIImage(cgImage: image).jpegData(compressionQuality: 0.72)
}
