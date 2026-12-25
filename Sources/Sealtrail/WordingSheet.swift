import SwiftUI

struct WordingSheet: View {
    let document: Document
    @Binding var approved: Wording?
    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    @State private var rules = ""
    @State private var review: Wording?
    @State private var failure: String?
    @FocusState private var editing: Bool

    private var ready: Wording? { review?.rules == rules ? review : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Review wording").font(.display(28)).tracking(-0.65)
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.plain).foregroundStyle(Color.muted)
                    .keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 26).padding(.vertical, 19)
            Divider()
            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Word pairs").font(.label(15))
                    Text("Enter one pair per line. Match the original capitalization.")
                        .font(.system(size: 13)).foregroundStyle(Color.muted).lineSpacing(2)
                    TextEditor(text: $rules).scrollContentBackground(.hidden).focused($editing).autocorrectionDisabled()
                        .font(.mono(13)).padding(9).panel(10)
                        .overlay(alignment: .topLeading) {
                            if rules.isEmpty {
                                Text("original | alternative").font(.mono(13)).foregroundStyle(Color.muted)
                                    .padding(12).allowsHitTesting(false)
                            }
                        }
                        .overlay { if editing { RoundedRectangle(cornerRadius: 10).stroke(Color.sea, lineWidth: 1.3) } }
                        .accessibilityLabel("Original word, vertical bar, alternative word. One pair per line.")
                    if workspace.demo && document.name == "Pilot programme.txt" {
                        Button("Try sample pairs", systemImage: "sparkles") {
                            rules = "new | updated\nrecord | log\nreview | examine\ncover | address\ncarry | take"
                        }.buttonStyle(.plain).foregroundStyle(Color.sea).font(.label(13))
                    }
                    Text("Use only equivalent words. Avoid names, quotations, legal terms and instructions.")
                        .font(.system(size: 12)).foregroundStyle(Color.muted).lineSpacing(2)
                }.frame(width: 236)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Eligible uses").font(.label(15))
                        Spacer()
                        if let ready {
                            Text("\(ready.sites.count) found").font(.label(12)).foregroundStyle(Color.sea)
                        }
                    }
                    if let ready {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 11) {
                                ForEach(ready.sites.indices, id: \.self) { i in
                                    let site = ready.sites[i]
                                    if i > 0 { Divider() }
                                    HStack(spacing: 7) {
                                        Text(verbatim: site.word).foregroundStyle(Color.ink)
                                        Image(systemName: "arrow.right").font(.system(size: 11))
                                        Text(verbatim: site.replacement)
                                    }.font(.label(13)).foregroundStyle(Color.sea)
                                    Text("\(site.before)\(Text(verbatim: site.word).bold().foregroundStyle(Color.ink))\(site.after)")
                                        .font(.system(size: 13)).lineSpacing(2)
                                        .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                                }
                            }.padding(15).frame(maxWidth: .infinity, alignment: .leading)
                        }.panel(12)
                        let count = ready.choices.count
                        Text("\(count) distinct contexts. Each copy changes \(count / 2). " +
                             (count < 48 ? "Below 48, wording only supports other marks." : "A trace needs 48 matching contexts to rely on wording alone."))
                            .font(.system(size: 12)).lineSpacing(2).foregroundStyle(Color.sea)
                            .padding(11).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.foam, in: .rect(cornerRadius: 10))
                    } else {
                        VStack(spacing: 13) {
                            if rules.isEmpty || failure != nil {
                                Image(systemName: failure == nil ? "text.magnifyingglass" : "info.circle")
                                    .font(.system(size: 26)).foregroundStyle(failure == nil ? Color.sea : .amber)
                                Text(failure ?? "Your choices will appear in context here. Each copy can use a different mix of the words you approve.")
                                    .font(.system(size: 14)).lineSpacing(3).multilineTextAlignment(.center)
                                    .foregroundStyle(Color.muted).frame(maxWidth: 290)
                            } else { ProgressView() }
                        }.frame(maxWidth: .infinity, maxHeight: .infinity).panel(12)
                    }
                }
            }.padding(25)
            Divider()
            HStack {
                if approved != nil {
                    Button("Remove pairs") { approved = nil; dismiss() }.buttonStyle(.small)
                } else {
                    Text("Approve only if both words fit every use.").font(.system(size: 13)).foregroundStyle(Color.muted)
                }
                Spacer()
                Button("Approve wording", systemImage: "checkmark") {
                    guard let ready else { return }
                    approved = ready
                    dismiss()
                }.buttonStyle(.action).disabled(ready == nil)
            }.padding(.horizontal, 25).frame(height: 75)
        }
        .frame(width: 748, height: 536).background(Color.canvas).foregroundStyle(Color.ink).tint(Color.sea)
        .onAppear { rules = approved?.rules ?? ""; editing = true }
        .task(id: rules) {
            failure = nil
            review = nil
            guard !rules.isEmpty, let vault = workspace.vault else { return }
            do {
                try await Task.sleep(for: .milliseconds(250))
                let result = try await vault.approve(document, pairs: rules)
                try Task.checkCancellation()
                review = result
            } catch is CancellationError { return }
            catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
    }
}
