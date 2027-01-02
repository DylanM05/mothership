import MothershipCore
import SwiftUI

struct SonarrMachinePreviewView: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?
    @State private var localHost = ""
    @State private var remoteHost = ""
    @State private var portInput = "8989"
    @State private var usesHTTPS = false
    @State private var basePath = ""
    @State private var localMode: SlotMode = .followMachine
    @State private var remoteMode: SlotMode = .followMachine
    @State private var localOverride = ""
    @State private var remoteOverride = ""

    private static let previewMachineID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!

    var body: some View {
        let evaluation = MachineLinkFormEvaluation.evaluate(
            machineID: Self.previewMachineID,
            localHost: localHost,
            remoteHost: remoteHost,
            portInput: portInput,
            usesHTTPS: usesHTTPS,
            basePath: basePath,
            localOverride: localMode == .override ? localOverride : nil,
            remoteOverride: remoteMode == .override ? remoteOverride : nil
        )

        NavigationStack {
            Form {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Preview only. Nothing is saved or sent. Does not verify reachability, identity, or certificates.")
                            Text("Leave out credentials, API keys, and secrets, including in paths.")
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "eye")
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    labeledField(
                        label: "Local host",
                        prompt: "e.g. 192.168.1.10",
                        accessibilityLabel: "Local machine host",
                        keyboardType: .URL,
                        contentType: .URL,
                        isSensitive: true,
                        field: .localHost,
                        text: $localHost
                    )
                    if let problem = evaluation.localHostProblem {
                        problemRow(for: problem, subject: "local host")
                    }

                    labeledField(
                        label: "Remote host",
                        prompt: "e.g. nas.your-tailnet.ts.net",
                        accessibilityLabel: "Remote machine host",
                        keyboardType: .URL,
                        contentType: .URL,
                        isSensitive: true,
                        field: .remoteHost,
                        text: $remoteHost
                    )
                    if let problem = evaluation.remoteHostProblem {
                        problemRow(for: problem, subject: "remote host")
                    }

                    if evaluation.missingMachineHost {
                        warningRow(
                            title: "Machine host required",
                            detail: "Enter at least one local or remote host to preview machine addresses.",
                            systemImage: "exclamationmark.circle.fill",
                            tint: .red
                        )
                    }
                } header: {
                    Text("Machine hosts")
                } footer: {
                    Text("Both fields are optional individually, but at least one is required. Pasted URLs keep only the host.")
                }

                Section {
                    labeledField(
                        label: "Port",
                        prompt: "8989",
                        accessibilityLabel: "Sonarr port",
                        keyboardType: .numberPad,
                        contentType: nil,
                        isSensitive: false,
                        field: .port,
                        text: $portInput
                    )
                    if let problem = evaluation.portProblem {
                        problemRow(for: problem, subject: "port")
                    }

                    Toggle("Use HTTPS", isOn: $usesHTTPS)
                        .accessibilityLabel("Use HTTPS for machine addresses")

                    labeledField(
                        label: "Base path",
                        prompt: "e.g. /sonarr",
                        accessibilityLabel: "Sonarr base path",
                        keyboardType: .URL,
                        contentType: nil,
                        isSensitive: true,
                        field: .basePath,
                        text: $basePath
                    )
                    if let problem = evaluation.pathProblem {
                        problemRow(for: problem, subject: "base path")
                    }
                } header: {
                    Text("Sonarr settings")
                } footer: {
                    Text("Sonarr usually uses port 8989. Base path is decoded text, not percent-encoded. Leave out credentials, API keys, and secrets, including in paths.")
                }

                slotSection(
                    .local,
                    mode: $localMode,
                    overrideText: $localOverride,
                    machineHostMissing: evaluation.localHostEmpty,
                    overrideProblem: evaluation.localOverrideProblem,
                    resolvedURL: evaluation.preview?.local
                )

                slotSection(
                    .remote,
                    mode: $remoteMode,
                    overrideText: $remoteOverride,
                    machineHostMissing: evaluation.remoteHostEmpty,
                    overrideProblem: evaluation.remoteOverrideProblem,
                    resolvedURL: evaluation.preview?.second
                )

                if evaluation.hasFieldProblems {
                    Section {
                        Text("Fix the highlighted fields to preview the addresses.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else if evaluation.missingResolvedAddress {
                    Section {
                        warningRow(
                            title: "At least one resolved address is required",
                            detail: "Enter a matching machine host or provide a valid override for at least one slot.",
                            systemImage: "exclamationmark.circle.fill",
                            tint: .red
                        )
                    } header: {
                        Text("Validation")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Sonarr machine preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        focusedField = nil
                        clearInputs()
                        dismiss()
                    }
                    .accessibilityLabel("Done")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Hide keyboard") {
                        focusedField = nil
                    }
                    .accessibilityLabel("Hide keyboard")
                }
            }
        }
        .onDisappear(perform: clearInputs)
    }

    @ViewBuilder
    private func slotSection(
        _ slot: Slot,
        mode: Binding<SlotMode>,
        overrideText: Binding<String>,
        machineHostMissing: Bool,
        overrideProblem: AddressProblem?,
        resolvedURL: URL?
    ) -> some View {
        Section {
            Picker("Source", selection: mode) {
                Text("Follow machine").tag(SlotMode.followMachine)
                Text("Override").tag(SlotMode.override)
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("\(slot.capitalizedName) address mode")

            if mode.wrappedValue == .override {
                labeledField(
                    label: "Override address (blank disables)",
                    prompt: slot.overridePrompt,
                    accessibilityLabel: "\(slot.capitalizedName) override address",
                    keyboardType: .URL,
                    contentType: .URL,
                    isSensitive: true,
                    field: slot == .local ? .localOverride : .remoteOverride,
                    text: overrideText
                )

                if overrideText.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Slot disabled. No \(slot.name) address will be used.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if let overrideProblem {
                    problemRow(for: overrideProblem, subject: "\(slot.name) override")
                }

                Button("Reset to machine address") {
                    overrideText.wrappedValue = ""
                    mode.wrappedValue = .followMachine
                }
                .accessibilityLabel("Reset \(slot.name) address to machine")
            } else if machineHostMissing {
                Text("No \(slot.name) machine host entered.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let resolvedURL {
                resolvedRow(url: resolvedURL)
            }
        } header: {
            Text(slot.title)
        }
    }

    private func labeledField(
        label: String,
        prompt: String,
        accessibilityLabel: String,
        keyboardType: UIKeyboardType,
        contentType: UITextContentType?,
        isSensitive: Bool,
        field: Field,
        text: Binding<String>
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField(prompt, text: text)
                .focused($focusedField, equals: field)
                .keyboardType(keyboardType)
                .textContentType(contentType)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .privacySensitive(isSensitive)
                .accessibilityLabel(accessibilityLabel)
        }
        .padding(.vertical, 2)
    }

    private func resolvedRow(url: URL) -> some View {
        let guidance = Self.safetyGuidance(for: AddressSafety.classify(url))

        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Inferred final URL")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(url.absoluteString)
                    .font(.footnote.monospaced())
                    .privacySensitive()
            }

            warningRow(
                title: guidance.title,
                detail: guidance.detail,
                systemImage: guidance.systemImage,
                tint: guidance.tint
            )
        }
        .padding(.vertical, 4)
    }

    private func problemRow(for problem: AddressProblem, subject: String) -> some View {
        let guidance = Self.problemGuidance(for: problem, subject: subject)
        return warningRow(
            title: guidance.title,
            detail: guidance.detail,
            systemImage: "exclamationmark.circle.fill",
            tint: .red
        )
    }

    private func warningRow(
        title: String,
        detail: String,
        systemImage: String,
        tint: Color
    ) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
        }
        .padding(.vertical, 2)
    }

    private func clearInputs() {
        localHost = ""
        remoteHost = ""
        portInput = "8989"
        usesHTTPS = false
        basePath = ""
        localMode = .followMachine
        remoteMode = .followMachine
        localOverride = ""
        remoteOverride = ""
    }

    private enum Field: Hashable {
        case localHost
        case remoteHost
        case port
        case basePath
        case localOverride
        case remoteOverride
    }

    private enum Slot {
        case local
        case remote

        var title: String {
            switch self {
            case .local: "Local address"
            case .remote: "Remote address"
            }
        }

        var name: String {
            switch self {
            case .local: "local"
            case .remote: "remote"
            }
        }

        var capitalizedName: String {
            switch self {
            case .local: "Local"
            case .remote: "Remote"
            }
        }

        var overridePrompt: String {
            switch self {
            case .local: "e.g. 192.168.1.55:8989"
            case .remote: "e.g. sonarr.example.com/sonarr"
            }
        }
    }

    private enum SlotMode: Hashable {
        case followMachine
        case override
    }

    private struct Guidance {
        let title: String
        let detail: String
        let systemImage: String
        let tint: Color
    }

    private static func safetyGuidance(for safety: AddressSafety) -> Guidance {
        switch safety {
        case .encrypted:
            Guidance(
                title: "HTTPS scheme",
                detail: "Certificate checks, service identity, and reachability are not verified by this preview.",
                systemImage: "lock",
                tint: .secondary
            )
        case .tailscale:
            Guidance(
                title: "Tailscale tunnel required",
                detail: "Plain HTTP to a Tailscale address requires an active Tailscale tunnel. Tunnel status and reachability are not checked here.",
                systemImage: "network.badge.shield.half.filled",
                tint: .orange
            )
        case .homeNetwork:
            Guidance(
                title: "Home network HTTP",
                detail: "Plain HTTP on a private or local address. Use only on a trusted home network. Reachability and service identity are not verified here.",
                systemImage: "wifi",
                tint: .orange
            )
        case .publicPlain:
            Guidance(
                title: "Public plain HTTP warning",
                detail: "Do not send credentials over plain HTTP to a public address. Use HTTPS or a Tailscale address with an active tunnel.",
                systemImage: "exclamationmark.triangle.fill",
                tint: .red
            )
        }
    }

    private static func problemGuidance(for problem: AddressProblem, subject: String) -> (title: String, detail: String) {
        if subject == "port" {
            return ("Invalid port", "Use a port number from 1 to 65535.")
        }
        if subject == "base path" {
            return (
                "Invalid base path",
                "Use decoded path text without ?, #, @, backslashes, control characters, or dot segments (. or ..)."
            )
        }
        switch problem {
        case .empty:
            return ("Missing \(subject)", "Enter a value for \(subject).")
        case .invalid:
            return (
                "Invalid \(subject)",
                "Enter a valid host or http/https URL without spaces, backslashes, dot segments, or malformed percent-encoding. Ports must be between 1 and 65535."
            )
        case .unsupportedScheme:
            return (
                "Unsupported scheme",
                "Use http:// or https://, or omit the scheme to let Mothership pick a default."
            )
        case .containsPassword:
            return (
                "Leave credentials out",
                "Remove any username or password from \(subject). Leave secrets and API keys out, including in paths."
            )
        }
    }
}

#Preview {
    SonarrMachinePreviewView()
}
