//
//  RTSPWidget.swift
//  RTSPWidget
//
//  A configurable widget that shows the latest snapshot of one camera.
//  The main app writes JPEG snapshots and camera metadata into the shared
//  App Group container; this widget only reads from there.
//

import WidgetKit
import SwiftUI
import AppKit
import AppIntents

// MARK: - Shared data (keep in sync with WidgetSharedData.swift in the app)

enum WidgetSharedData {
    static let appGroupID = "group.BBLER.RTSP-watcher"
    static let widgetKind = "CameraSnapshotWidget"
    static let metadataFileName = "widget-cameras.json"

    struct Entry: Codable {
        var id: UUID
        var name: String
        var updatedAt: Date?
    }

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    static func entries() -> [Entry] {
        guard let container = containerURL,
              let data = try? Data(contentsOf: container.appendingPathComponent(metadataFileName)) else {
            return []
        }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    static func snapshotImage(for id: UUID) -> NSImage? {
        guard let container = containerURL else { return nil }
        let url = container.appendingPathComponent("snapshot-\(id.uuidString).jpg")
        return NSImage(contentsOf: url)
    }
}

// MARK: - Widget configuration intent (camera picker)

struct CameraOption: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Camera"
    static let defaultQuery = CameraQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct CameraQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [CameraOption] {
        allOptions().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [CameraOption] {
        allOptions()
    }

    func defaultResult() async -> CameraOption? {
        allOptions().first
    }

    private func allOptions() -> [CameraOption] {
        WidgetSharedData.entries().map {
            CameraOption(id: $0.id.uuidString, name: $0.name)
        }
    }
}

struct SelectCameraIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Select Camera"
    static let description = IntentDescription("Choose which camera to show.")

    @Parameter(title: "Camera")
    var camera: CameraOption?
}

// MARK: - Timeline

struct SnapshotEntry: TimelineEntry {
    var date: Date
    var cameraName: String?
    var image: NSImage?
    var updatedAt: Date?
}

struct SnapshotProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, cameraName: "Camera", image: nil, updatedAt: nil)
    }

    func snapshot(for configuration: SelectCameraIntent, in context: Context) async -> SnapshotEntry {
        entry(for: configuration)
    }

    func timeline(for configuration: SelectCameraIntent, in context: Context) async -> Timeline<SnapshotEntry> {
        // The app also pushes reloads whenever it writes fresh snapshots;
        // this interval only covers periods where the app is not running.
        Timeline(entries: [entry(for: configuration)],
                 policy: .after(Date().addingTimeInterval(15 * 60)))
    }

    private func entry(for configuration: SelectCameraIntent) -> SnapshotEntry {
        let entries = WidgetSharedData.entries()
        let selected = configuration.camera
            .flatMap { option in entries.first { $0.id.uuidString == option.id } }
            ?? entries.first
        guard let selected else {
            return SnapshotEntry(date: .now, cameraName: nil, image: nil, updatedAt: nil)
        }
        return SnapshotEntry(date: .now,
                             cameraName: selected.name,
                             image: WidgetSharedData.snapshotImage(for: selected.id),
                             updatedAt: selected.updatedAt)
    }
}

// MARK: - View

struct CameraSnapshotView: View {
    var entry: SnapshotEntry

    var body: some View {
        ZStack {
            if let image = entry.image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "video.slash")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text(entry.cameraName ?? "No cameras configured")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Text("Open RTSP Watcher")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(8)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if entry.image != nil, let name = entry.cameraName {
                HStack(spacing: 4) {
                    Text(name)
                        .fontWeight(.medium)
                    if let updatedAt = entry.updatedAt {
                        Text(updatedAt, style: .relative)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .font(.caption2)
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(colors: [.black.opacity(0.7), .clear],
                                   startPoint: .bottom, endPoint: .top)
                )
            }
        }
        .containerBackground(.black, for: .widget)
    }
}

// MARK: - Widget

struct CameraSnapshotWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetSharedData.widgetKind,
                               intent: SelectCameraIntent.self,
                               provider: SnapshotProvider()) { entry in
            CameraSnapshotView(entry: entry)
        }
        .configurationDisplayName("Camera Snapshot")
        .description("Shows the latest snapshot of one of your cameras.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
