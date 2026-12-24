#if os(iOS)
import Foundation
import UniformTypeIdentifiers
import StrandCore
import StrandImport
import WhoopStore

/// The Training tab's "Import": several workout files (GPX, TCX or FIT, from any watch or app) picked at once,
/// stored by the shared `ActivityFileImport`, then one summary of how many came in and which files did not
/// (#99, #113). Data Sources keeps its single-file import beside it.
@MainActor
enum ForgeWorkoutImport {

    /// The finished import, for the summary alert.
    struct Summary: Identifiable {
        let id = UUID()
        let imported: Int
        let failedNames: [String]

        var title: String {
            failedNames.isEmpty ? String(localized: "Import finished") : String(localized: "Import partly finished")
        }

        var message: String {
            var lines = [String(localized: "Workouts imported: \(imported)")]
            if !failedNames.isEmpty {
                lines.append(String(localized: "Not recognised as a workout: \(failedNames.joined(separator: ", "))"))
            }
            return lines.joined(separator: "\n")
        }
    }

    static var fileTypes: [UTType] {
        [UTType(filenameExtension: "gpx") ?? .xml, UTType(filenameExtension: "tcx") ?? .xml,
         UTType(filenameExtension: "fit") ?? .data, .xml, .data]
    }

    /// Pick, import and refresh. Nil when the picker was cancelled.
    static func run(repo: Repository, model: AppModel) async -> Summary? {
        let urls = await DocumentPicker.importFiles(fileTypes)
        guard !urls.isEmpty else { return nil }
        guard let store = await repo.storeHandle() else {
            return Summary(imported: 0, failedNames: urls.map(\.lastPathComponent))
        }
        var files: [ActivityFileImport.File] = []
        var unreadable: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) {
                files.append(.init(name: url.lastPathComponent, data: data))
            } else {
                unreadable.append(url.lastPathComponent)
            }
        }
        let batch = await ActivityFileImport.importFiles(files, store: store)
        if batch.importedCount > 0 {
            // The files' source as a device, so a strap-less day can take its heart rate (#137 B1). Paired, never
            // active, so it cannot displace the strap.
            let now = Int(Date().timeIntervalSince1970)
            model.registerDevice(PairedDevice(id: ActivityFileImporter.sourceId, brand: "Workout files", model: "",
                                              sourceKind: .activityFile, capabilities: [.hr], status: .paired,
                                              addedAt: now, lastSeenAt: now),
                                 makeActive: false)
            await repo.refresh()
        }
        return Summary(imported: batch.importedCount, failedNames: unreadable + batch.failedNames)
    }
}
#endif
