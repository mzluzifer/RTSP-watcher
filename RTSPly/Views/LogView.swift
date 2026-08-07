//
//  LogView.swift
//  RTSPly
//

import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Shows the in-memory application log (connection attempts, errors, …),
/// newest entries first.
struct LogView: View {
    @Environment(\.dismiss) private var dismiss

    private var log = AppLog.shared

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack {
                Text("Logs")
                    .font(.title2.bold())
                Spacer()
                AppLogoView(size: 36)
            }
            .padding()

            Divider()

            entriesList

            Divider()

            HStack {
                Button("Clear", systemImage: "trash") {
                    log.clear()
                }
                .disabled(log.entries.isEmpty)
                Button("Copy All", systemImage: "doc.on.doc") {
                    copyAllEntries()
                }
                .disabled(log.entries.isEmpty)
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 560, height: 480)
        #else
        NavigationStack {
            entriesList
                .navigationTitle("Logs")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                    #if os(iOS)
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button("Clear", systemImage: "trash") {
                            log.clear()
                        }
                        .disabled(log.entries.isEmpty)
                        Spacer()
                        Button("Copy All", systemImage: "doc.on.doc") {
                            copyAllEntries()
                        }
                        .disabled(log.entries.isEmpty)
                    }
                    #else
                    ToolbarItem(placement: .automatic) {
                        Button("Clear", systemImage: "trash") {
                            log.clear()
                        }
                        .disabled(log.entries.isEmpty)
                    }
                    #endif
                }
        }
        #endif
    }

    @ViewBuilder
    private var entriesList: some View {
        if log.entries.isEmpty {
            Text("No log entries yet.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(log.entries.reversed()) { entry in
                        entryRow(entry)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            #if !os(tvOS)
            .textSelection(.enabled)
            #endif
        }
    }

    private func entryRow(_ entry: AppLog.Entry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(entry.date.formatted(date: .omitted, time: .standard))
                .foregroundStyle(.secondary)
            Text(entry.message)
                .foregroundStyle(entry.level == .error ? .red : .primary)
        }
        .font(.caption.monospaced())
    }

    private func copyAllEntries() {
        let text = log.entries
            .map { "\($0.date.formatted(date: .abbreviated, time: .standard))  \($0.message)" }
            .joined(separator: "\n")
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #elseif os(iOS)
        UIPasteboard.general.string = text
        #endif
    }
}

#Preview {
    LogView()
}
