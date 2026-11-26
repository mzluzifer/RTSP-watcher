//
//  ImpressumView.swift
//  RTSPly
//

import SwiftUI

/// Legal notice (Impressum) and privacy summary. The body is intentionally
/// German-only: it is a legal document required by German law.
struct ImpressumView: View {
    @Environment(\.dismiss) private var dismiss

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack {
                Text("Impressum")
                    .font(.title2.bold())
                Spacer()
                AppLogoView(size: 36)
            }
            .padding()

            Divider()

            scrollContent

            Divider()

            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 480, height: 540)
        #else
        NavigationStack {
            scrollContent
                .navigationTitle("Impressum")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        #endif
    }

    private var scrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                section("Angaben gemäß § 5 DDG", """
                Philipp Brunner
                Bergstraße 14
                55595 Weinsheim
                Deutschland
                """)

                section("Kontakt", """
                E-Mail: brunner@bbler.net
                """)

                section("Verantwortlich für den Inhalt", """
                Philipp Brunner
                """)

                section("Haftungsausschluss", """
                Diese App stellt Videostreams von Kameras dar, die vom Nutzer \
                selbst konfiguriert werden. Für die Inhalte der angezeigten \
                Streams sowie für die rechtmäßige Nutzung der eingebundenen \
                Kameras ist ausschließlich der Nutzer verantwortlich.
                """)

                section("Datenschutz", """
                RTSPly erhebt, speichert oder überträgt keine \
                personenbezogenen Daten an den Entwickler oder an Dritte. \
                Kamera-Einstellungen werden auf Ihrem Gerät gespeichert und – \
                sofern die iCloud-Synchronisierung aktiviert ist – über Ihren \
                eigenen iCloud-Account mit Ihren anderen Geräten abgeglichen. \
                Kamera-Passwörter liegen im Schlüsselbund und werden, wenn \
                der iCloud-Schlüsselbund aktiviert ist, ebenfalls über diesen \
                synchronisiert. Der Entwickler hat keinen Zugriff auf diese \
                Daten. Zugangsdaten werden nur für die direkte Verbindung zu \
                Ihren Kameras verwendet. Videostreams werden direkt zwischen \
                diesem Gerät und Ihren Kameras übertragen.
                """)

                Text("App-Version: \(appVersion)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}
