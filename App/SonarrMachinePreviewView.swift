import MothershipCore
import SwiftUI

struct SonarrMachinePreviewView: View {
    @Environment(\.dismiss) private var dismiss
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
        let evaluation = evaluate()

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
                    title: "Local address",
                    slotLabel: "local",
                    mode: $localMode,
                    overrideText: $localOverride,
                    prompt: "e.g. 192.168.1.55:8989",
                    modeAccessibilityLabel: "Local address mode",
                    overrideAccessibilityLabel: "Local override address",
                    resetAccessibilityLabel: "Reset local address to machine",
                    urlAccessibilityLabel: "Inferred local Sonarr URL",
                    machineHostMissing: evaluation.localHostEmpty,
                    overrideProblem: evaluation.localOverrideProblem,
                    resolvedURL: evaluation.preview?.local
                )

                slotSection(
                    title: "Remote address",
                    slotLabel: "remote",
                    mode: $remoteMode,
                    overrideText: $remoteOverride,
                    prompt: "e.g. sonarr.example.com/sonarr",
                    modeAccessibilityLabel: "Remote address mode",
                    overrideAccessibilityLabel: "Remote override address",
                    resetAccessibilityLabel: "Reset remote address to machine",
                    urlAccessibilityLabel: "Inferred remote Sonarr URL",
                    machineHostMissing: evaluation.remoteHostEmpty,
                    overrideProblem: evaluation.remoteOverrideProblem,
                    resolvedURL: evaluation.preview?.second
                )

                if evaluation.missingResolvedAddress {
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
            .navigationTitle("Sonarr machine preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        clearInputs()
                        dismiss()
                    }
                    .accessibilityLabel("Done")
                }
            }
        }
        .onDisappear(perform: clearInputs)
    }

    @ViewBuilder
    private func slotSection(
        title: String,
        slotLabel: String,
        mode: Binding<SlotMode>,
        overrideText: Binding<String>,
        prompt: String,
        modeAccessibilityLabel: String,
        overrideAccessibilityLabel: String,
        resetAccessibilityLabel: String,
        urlAccessibilityLabel: String,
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
            .accessibilityLabel(modeAccessibilityLabel)

            if mode.wrappedValue == .override {
                labeledField(
                    label: "Override address (blank disables)",
                    prompt: prompt,
                    accessibilityLabel: overrideAccessibilityLabel,
                    keyboardType: .URL,
                    contentType: .URL,
                    isSensitive: true,
                    text: overrideText
                )

                if overrideText.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Slot disabled. No \(slotLabel) address will be used.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if let overrideProblem {
                    problemRow(for: overrideProblem, subject: "\(slotLabel) override")
                }

                Button("Reset to machine address") {
                    overrideText.wrappedValue = ""
                    mode.wrappedValue = .followMachine
                }
                .accessibilityLabel(resetAccessibilityLabel)
            } else if machineHostMissing {
                Text("No \(slotLabel) machine host entered.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let resolvedURL {
                resolvedRow(
                    url: resolvedURL,
                    urlAccessibilityLabel: urlAccessibilityLabel
                )
            }
        } header: {
            Text(title)
        }
    }

    private func labeledField(
        label: String,
        prompt: String,
        accessibilityLabel: String,
        keyboardType: UIKeyboardType,
        contentType: UITextContentType?,
        isSensitive: Bool,
        text: Binding<String>
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField(prompt, text: text)
                .keyboardType(keyboardType)
                .textContentType(contentType)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .privacySensitive(isSensitive)
                .accessibilityLabel(accessibilityLabel)
        }
        .padding(.vertical, 2)
    }

    private func resolvedRow(url: URL, urlAccessibilityLabel: String) -> some View {
        let guidance = Self.safetyGuidance(for: AddressSafety.classify(url))

        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Inferred final URL")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(url.absoluteString)
                    .font(.footnote.monospaced())
                    .privacySensitive()
                    .accessibilityLabel(urlAccessibilityLabel)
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

    private func evaluate() -> PreviewEvaluation {
        let localHostEmpty = localHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let remoteHostEmpty = remoteHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let missingMachineHost = localHostEmpty && remoteHostEmpty

        let localHostProblem = localHostEmpty ? nil : validateHost(localInput: localHost, secondInput: "")
        let remoteHostProblem = remoteHostEmpty ? nil : validateHost(localInput: "", secondInput: remoteHost)

        let machine: Machine?
        if !missingMachineHost && localHostProblem == nil && remoteHostProblem == nil {
            machine = try? Machine(
                id: Self.previewMachineID,
                localInput: localHost,
                secondInput: remoteHost
            )
        } else {
            machine = nil
        }

        let portProblem = validatePort(portInput)
        let pathProblem = portProblem == nil ? validatePath(portInput: portInput, usesHTTPS: usesHTTPS, path: basePath) : nil

        let localOverrideInput: String? = localMode == .override ? localOverride : nil
        let remoteOverrideInput: String? = remoteMode == .override ? remoteOverride : nil

        let localOverrideProblem: AddressProblem?
        if let localOverrideInput,
           !localOverrideInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           portProblem == nil {
            localOverrideProblem = validateOverride(portInput: portInput, ownLocal: localOverrideInput, ownSecond: nil)
        } else {
            localOverrideProblem = nil
        }

        let remoteOverrideProblem: AddressProblem?
        if let remoteOverrideInput,
           !remoteOverrideInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           portProblem == nil {
            remoteOverrideProblem = validateOverride(portInput: portInput, ownLocal: nil, ownSecond: remoteOverrideInput)
        } else {
            remoteOverrideProblem = nil
        }

        let preview: MachineLinkPreview?
        if let machine,
           portProblem == nil,
           pathProblem == nil,
           localOverrideProblem == nil,
           remoteOverrideProblem == nil,
           let link = try? MachineLink(
               machineID: machine.id,
               portInput: portInput,
               usesHTTPS: usesHTTPS,
               path: basePath,
               ownLocal: localOverrideInput,
               ownSecond: remoteOverrideInput
           ) {
            preview = link.resolved(for: machine)
        } else {
            preview = nil
        }

        let missingResolvedAddress = preview.map { !$0.hasAddress } ?? false

        return PreviewEvaluation(
            localHostEmpty: localHostEmpty,
            remoteHostEmpty: remoteHostEmpty,
            missingMachineHost: missingMachineHost,
            localHostProblem: localHostProblem,
            remoteHostProblem: remoteHostProblem,
            portProblem: portProblem,
            pathProblem: pathProblem,
            localOverrideProblem: localOverrideProblem,
            remoteOverrideProblem: remoteOverrideProblem,
            preview: preview,
            missingResolvedAddress: missingResolvedAddress
        )
    }

    private func validateHost(localInput: String, secondInput: String) -> AddressProblem? {
        do {
            _ = try Machine(id: Self.previewMachineID, localInput: localInput, secondInput: secondInput)
            return nil
        } catch {
            return error
        }
    }

    private func validatePort(_ portInput: String) -> AddressProblem? {
        do {
            _ = try MachineLink(machineID: Self.previewMachineID, portInput: portInput)
            return nil
        } catch {
            return error
        }
    }

    private func validatePath(portInput: String, usesHTTPS: Bool, path: String) -> AddressProblem? {
        do {
            _ = try MachineLink(
                machineID: Self.previewMachineID,
                portInput: portInput,
                usesHTTPS: usesHTTPS,
                path: path
            )
            return nil
        } catch {
            return error
        }
    }

    private func validateOverride(portInput: String, ownLocal: String?, ownSecond: String?) -> AddressProblem? {
        do {
            _ = try MachineLink(
                machineID: Self.previewMachineID,
                portInput: portInput,
                ownLocal: ownLocal,
                ownSecond: ownSecond
            )
            return nil
        } catch {
            return error
        }
    }

    private enum SlotMode: Hashable {
        case followMachine
        case override
    }

    private struct PreviewEvaluation {
        let localHostEmpty: Bool
        let remoteHostEmpty: Bool
        let missingMachineHost: Bool
        let localHostProblem: AddressProblem?
        let remoteHostProblem: AddressProblem?
        let portProblem: AddressProblem?
        let pathProblem: AddressProblem?
        let localOverrideProblem: AddressProblem?
        let remoteOverrideProblem: AddressProblem?
        let preview: MachineLinkPreview?
        let missingResolvedAddress: Bool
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
