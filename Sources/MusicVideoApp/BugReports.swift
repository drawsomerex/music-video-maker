// "Report a problem": anyone can tell the author about a bug from inside the app.
//
// How it works: the report goes to the author's own small relay (a Google Apps Script, relay/apps-script/README.md), which adds it to a Google Sheet and emails the author.
// The app holds no password or key (the relay's address only lets a report be sent, never read), and only what the person types plus the app
// version, macOS version and Mac type is sent. Never songs, lyrics, files, folders or keys.
import SwiftUI
import AppKit
import MVCore

@MainActor
final class ReportCenter: ObservableObject {
    @Published var sending = false
    @Published var error: String?

    static var endpoint: URL? { let baked = Updater.info["MVReportURL"] as? String ?? ""; let s = baked.isEmpty ? (ProcessInfo.processInfo.environment["MV_REPORT_URL"] ?? "") : baked; return s.isEmpty ? nil : URL(string: s) }

    static func technical() -> [String: String] {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var size = 0; sysctlbyname("hw.model", nil, &size, nil, 0)
        var m = [CChar](repeating: 0, count: max(1, size)); sysctlbyname("hw.model", &m, &size, nil, 0)
        let ram = Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824)
        return ["version": Updater.current, "macos": "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)", "mac": "\(String(cString: m)), \(ram) GB"]
    }

    /// Sends a report. Returns true when it was sent; otherwise `error` says what to do.
    func send(text: String, screen: String, includeTechnical: Bool) async -> Bool {
        sending = true; error = nil; defer { sending = false }
        let outcome = await ReportSender.send(ReportSender.payload(text: text, screen: screen, technical: includeTechnical ? Self.technical() : nil), to: Self.endpoint)
        error = ReportSender.message(for: outcome)
        return outcome == .sent
    }
}

struct ReportSheet: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var center: ReportCenter
    init(center: ReportCenter) { self.center = center }
    @Environment(\.dismiss) var dismiss
    @State private var text = ""
    @State private var includeTech = true
    @State private var sent = false
    @State private var hidden = ""            // bots fill this in; people never see it (the relay ignores such reports)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "ladybug.fill").font(.system(size: 26)).foregroundStyle(.tint)
                Text("Report a problem").font(.title2.bold())
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).help("Close this window.")
            }
            form
        }
        .padding(22).frame(minWidth: 560, idealWidth: 620, minHeight: 420, idealHeight: 500)
        .onAppear { if text.isEmpty { text = model.reportPrefill } }
    }

    var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            if sent {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(.green)
                    Text("Thank you — your report was sent.").font(.title3.bold())
                    Text("The author will read it. You do not need to do anything else.").foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Done") { dismiss() }.buttonStyle(.borderedProminent).help("Closes this window.")
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("What went wrong? Write it in your own words — what you pressed and what happened instead.").font(.callout).foregroundStyle(.secondary)
                TextEditor(text: $text).font(.body).scrollContentBackground(.hidden).padding(8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
                    .help("Describe the problem. The more detail, the easier it is to fix.")
                TextField("", text: $hidden).frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
                Toggle("Include the app version and the type of Mac (helps find the cause)", isOn: $includeTech).toggleStyle(.checkbox)
                    .help("Sends the app version, macOS version and Mac model. Never your songs, lyrics, files, folders or keys.")
                Text("Your songs, lyrics, files and keys are never sent.").font(.caption).foregroundStyle(.tertiary)
                if let e = center.error { Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout) }
                HStack {
                    if ReportCenter.endpoint == nil {
                        Text("Sending is not set up in this copy of the app.").font(.callout).foregroundStyle(.orange)
                        Button("Copy my report") { copyReport() }.help("Copies your report so you can paste it into an email or message to the author.")
                    }
                    Spacer()
                    if center.sending { ProgressView().controlSize(.small) }
                    Button { Task { if !hidden.isEmpty { sent = true; return }; if await center.send(text: text, screen: model.screenName, includeTechnical: includeTech) { sent = true; model.reportPrefill = "" } } } label: { Label("Send report", systemImage: "paperplane.fill").padding(.horizontal, 8) }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).count < 5 || center.sending || ReportCenter.endpoint == nil)
                        .help("Sends your report to the author. It takes a few seconds.")
                }
            }
        }
    }

    func reportText() -> String {
        let t = ReportCenter.technical()
        return text + (includeTech ? "\n\n(App \(t["version"] ?? "") · macOS \(t["macos"] ?? "") · \(t["mac"] ?? "") · screen: \(model.screenName))" : "")
    }
    func copyReport() { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(reportText(), forType: .string) }
}
