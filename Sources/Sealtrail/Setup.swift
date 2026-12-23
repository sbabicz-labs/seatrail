import CryptoKit
import SwiftUI

struct Setup: View {
    @Environment(Workspace.self) private var workspace
    @State private var mode: Protection = SecureEnclave.isAvailable ? .enclave : .software
    @State private var tokens: [String] = []
    @State private var selected: String?
    @State private var checking = false
    @State private var checked = false

    private func detail(_ type: Protection) -> String {
        switch type {
        case .software: "Software keys encrypted with your login keychain."
        case .enclave: SecureEnclave.isAvailable ? "Device-bound keys generated inside this Mac." : "Unavailable on this Mac."
        case .piv: "Use a provisioned PIV key to unlock software keys."
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Brand()
                Spacer(minLength: 4)
                Engraving().frame(maxWidth: 500, maxHeight: 405)
                Spacer(minLength: 10)
                Text("Give every copy\na fingerprint.").font(.display(42)).tracking(-1.35).foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Send a different copy to each person. Trace a document back to its recipient if it resurfaces.")
                    .font(.system(size: 15)).lineSpacing(4).foregroundStyle(Color(rgb: 0xCADED8)).padding(.top, 13)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 45).padding(.vertical, 48)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(RadialGradient(colors: [Color(rgb: 0x195246), .pine, Color(rgb: 0x0A2728)],
                center: UnitPoint(x: 0.6, y: 0.34), startRadius: 0, endRadius: 485))
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.shield.fill").font(.system(size: 13))
                        Kicker("Local vault")
                    }.foregroundStyle(Color.sea)
                    Text(workspace.exists ? "Welcome back" : "Set up your vault")
                        .font(.display(34)).tracking(-0.8)
                    Text(workspace.exists
                         ? "Unlock this Mac’s encrypted library to create copies or identify a document."
                         : "Choose how to protect your keys. All three options use ML-KEM-1024 and ML-DSA-87.")
                        .font(.system(size: 15)).lineSpacing(3).foregroundStyle(Color.muted)
                    if !workspace.exists {
                        VStack(spacing: 9) {
                            ForEach([Protection.enclave, .software, .piv]) { option in
                                choice(option)
                            }
                        }.padding(.vertical, 2)
                        if mode == .piv {
                            tokenPicker
                        } else {
                            Label("Keep this Mac and its keychain. Without them, you may lose access to your records.",
                                  systemImage: "info.circle")
                                .font(.system(size: 12.5)).lineSpacing(2).foregroundStyle(Color.muted)
                        }
                    }
                    Button {
                        workspace.unlock(workspace.exists ? nil : mode, token: selected)
                    } label: {
                        HStack {
                            Text(workspace.exists ? "Unlock vault" : "Generate keys & create vault")
                            Image(systemName: "arrow.right")
                        }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.action)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!workspace.exists && mode == .piv && selected == nil)
                    Button { workspace.unlock(.software, sample: true) } label: {
                        Label("Explore with sample files", systemImage: "play.circle")
                            .font(.label(13)).foregroundStyle(Color.sea).frame(maxWidth: .infinity)
                    }.buttonStyle(.plain).padding(.vertical, 4)
                }
                .frame(maxWidth: 450, alignment: .leading).padding(.horizontal, 42).padding(.vertical, 32)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
            .frame(minWidth: 530, maxWidth: 640)
        }
        .foregroundStyle(Color.ink)
        .background(Color.canvas)
        .ignoresSafeArea()
    }

    private func choice(_ option: Protection) -> some View {
        let active = mode == option
        return Button {
            mode = option
            if option == .piv && !checked { refresh() }
        } label: {
            HStack(spacing: 13) {
                Image(systemName: option.symbol).font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Color.sea).frame(width: 27)
                VStack(alignment: .leading, spacing: 4) {
                    Text(option.title).font(.label(14.5))
                    Text(detail(option)).font(.system(size: 12.5)).foregroundStyle(Color.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 19)).foregroundStyle(active ? Color.sea : .muted.opacity(0.65))
            }
            .padding(.horizontal, 15).padding(.vertical, 14)
            .background(active ? Color.foam : .paper, in: .rect(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13)
                .strokeBorder(active ? Color.sea : .hairline, lineWidth: active ? 1.4 : 1))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(option == .enclave && !SecureEnclave.isAvailable)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var tokenPicker: some View {
        HStack {
            if tokens.isEmpty {
                Text(checking ? "Checking for keys…" : "No compatible key. Insert a PIV token with a decryption certificate.")
                    .font(.system(size: 12.5)).foregroundStyle(Color.muted)
            } else {
                Picker("PIV key", selection: $selected) {
                    Text("Select a fingerprint").tag(String?.none)
                    ForEach(tokens, id: \.self) { key in
                        Text(String(key.prefix(20)) + "…").tag(String?.some(key))
                    }
                }
            }
            Spacer()
            Button("Refresh", systemImage: "arrow.clockwise", action: refresh)
                .buttonStyle(.small).disabled(checking)
        }
    }

    private func refresh() {
        checking = true
        Task {
            defer { checking = false; checked = true }
            do {
                tokens = try await Task.detached { try TokenKey.available().map(\.id) }.value
                if !tokens.contains(selected ?? "") { selected = nil }
            } catch { workspace.failure = error.localizedDescription }
        }
    }
}
