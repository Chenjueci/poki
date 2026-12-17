import SwiftUI

/// Home actions are direct controls. Opening the address book never starts a call.
struct LiveHomeActions: View {
    let defaults: UserDefaults
    let start: () -> Void
    let models: () -> Void
    @State private var showingPeople = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 12) {
            Button(action: start) {
                HStack(spacing: 12) {
                    Image(systemName: "waveform").font(.title2)
                        .frame(width: 40, height: 40)
                        .background(.white.opacity(0.15), in: Circle())
                    Text("Talk live").font(.headline)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").font(.headline)
                        .padding(.trailing, 8)
                }
                .padding(12)
                .foregroundStyle(.white)
                .background(LinearGradient(colors: [Color(hex: 0x116A84), Color(hex: 0x3859CC), Color(hex: 0x6743CF)],
                                           startPoint: .leading, endPoint: .trailing),
                            in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .shadow(color: Color.indigo.opacity(0.23), radius: 14, y: 6)
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
            }
            .accessibilityIdentifier("home.startLive")
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                shortcut("Models", symbol: "sparkles", action: models)
                    .accessibilityIdentifier("home.models")
                shortcut("WeChat names", symbol: "person.2.fill") { showingPeople = true }
                    .accessibilityIdentifier("home.wechatNames")
            }
        }
        .frame(maxWidth: 366)
        .buttonStyle(PressedDimStyle())
        .padding(.top, 10)
        .sheet(isPresented: $showingPeople) { ContactShortcuts(defaults: defaults) }
    }

    private func shortcut(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(.primary.opacity(0.08)))
        }
    }
}

struct ContactShortcuts: View {
    let defaults: UserDefaults
    @Environment(\.dismiss) private var dismiss
    @State private var editing: ContactRole?
    @State private var names: [String: String] = [:]

    private func load() {
        names = Dictionary(uniqueKeysWithValues: ContactRole.all.compactMap { role in
            role.saved(in: defaults).map { (role.id, $0) }
        })
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Image(systemName: "bubble.left.and.text.bubble.right.fill").font(.title2)
                        Text("Use the names you say at home").font(.title2.bold())
                        Text("For example, say “打开微信给老婆发消息”. Sato will look for her WeChat name and ask what to write.")
                            .font(.subheadline).foregroundStyle(.white.opacity(0.90))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(21).foregroundStyle(.white)
                    .background(LinearGradient(colors: [Color(hex: 0x16395D), Color(hex: 0x145F5C)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing))
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    ForEach(ContactRole.all) { role in
                        Button { editing = role } label: {
                            HStack(spacing: 12) {
                                Image(systemName: role.symbol)
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 36, height: 36)
                                    .background(Color.accentColor.opacity(0.10), in: Circle())
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: role.names.prefix(2).joined(separator: " · "))
                                        .font(.body.weight(.medium)).foregroundStyle(.primary)
                                    if let name = names[role.id] {
                                        Text(verbatim: name).font(.subheadline).foregroundStyle(.secondary)
                                    } else {
                                        Text("Search by relationship").font(.footnote).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: names[role.id] == nil ? "plus.circle" : "checkmark.circle.fill")
                                    .foregroundStyle(names[role.id] == nil ? Color.secondary : Color.green)
                            }
                            .padding(.vertical, 4).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("contacts." + role.id)
                    }
                } header: { Text("Chinese voice and chat") } footer: {
                    Text("Saved on this iPhone. Only a matching request uses the saved name. It may appear in WeChat searches, model requests and chat history. No address book access is required.")
                }
            }
            .navigationTitle("WeChat names")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear(perform: load)
            .sheet(item: $editing) { role in
                ContactNameEditor(role: role, original: names[role.id]) { value in
                    role.save(value, in: defaults)
                    load()
                }
            }
        }
    }
}

private struct ContactNameEditor: View {
    let role: ContactRole
    let original: String?
    let save: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var value = ""
    @State private var removing = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(verbatim: role.names.joined(separator: "  ·  ")).font(.headline)
                    TextField("Exact WeChat remark", text: $value)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .privacySensitive()
                } header: { Text("One person for these names") } footer: {
                    Text("Copy the exact name from the chat title, including spaces and emoji. Use a unique remark of up to 40 characters.")
                }
                if original != nil {
                    Button("Remove saved name", role: .destructive) { removing = true }
                        .confirmationDialog("Remove saved name?", isPresented: $removing) {
                            Button("Remove saved name", role: .destructive) { save(nil); dismiss() }
                        }
                }
            }
            .navigationTitle("WeChat contact")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { value = original ?? "" }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let name = ContactRole.cleaned(value) else { return }
                        save(name)
                        dismiss()
                    }
                    .disabled(ContactRole.cleaned(value) == nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ContactProgress: View {
    let stage: WeChatLookup.Stage

    private var title: LocalizedStringKey {
        switch stage {
        case .launch: "Opening WeChat"
        case .search, .enter: "Finding the contact"
        case .candidate: "Checking the contact"
        case .chat: "Chat title matched"
        case .ambiguous: "Check the WeChat name"
        }
    }

    var body: some View {
        Label(title, systemImage: stage == .ambiguous ? "person.crop.circle.badge.questionmark" : "person.text.rectangle")
            .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            .accessibilityIdentifier("contacts.progress")
    }
}
