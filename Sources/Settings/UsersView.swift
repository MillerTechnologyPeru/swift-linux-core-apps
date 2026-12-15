//
//  UsersView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import FilesCore
import Foundation
import Observation
import SettingsCore

/// The people who can log in, kept in step with the accounts service.
@Observable
final class UsersModel {

    /// Whoever's logged in first. Only them, without the service.
    private(set) var users = [UserAccount.current()]

    /// Whether the service is there to change anything.
    private(set) var canChange = false

    /// What changes whoever's logged in without the service, if it's
    /// installed.
    private let own = OwnAccountClient.installed()

    /// Whether someone's password, name and number can be changed here.
    func canChangeDetails(of user: UserAccount) -> Bool {
        canChange || isOwn(user)
    }

    /// Whether it's done without the service, which knows no numbers and
    /// asks for no current password.
    func isOwn(_ user: UserAccount) -> Bool {
        own != nil && user.id == current
    }

    private(set) var hasRead = false

    var problem: String?

    /// Whoever's logged in.
    let current = UserAccount.current().id

    @ObservationIgnored private var client: UsersClient?

    @ObservationIgnored private var hasStarted = false

    @ObservationIgnored private var following: Task<Void, Never>?

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        guard let client = try? await UsersClient.connect() else {
            hasRead = true
            return
        }
        self.client = client
        let changes = await client.changes()
        await refresh()
        following = Task { [weak self] in
            for await _ in changes {
                await self?.refresh()
            }
        }
    }

    func refresh() async {
        // As the system has it now: whoever's logged in can change it
        // without the service.
        let own = UserAccount.current()
        var users = await client?.read()
        canChange = users != nil
        hasRead = true
        if let index = users?.firstIndex(where: { $0.id == own.id }) {
            users?[index].phoneNumber = own.phoneNumber
        }
        let all = users ?? [own]
        if all != self.users { self.users = all }
    }

    /// Whether someone's the only one who may change the system, and so
    /// has to stay one.
    func isLastAdministrator(_ user: UserAccount) -> Bool {
        user.isAdministrator && users.filter(\.isAdministrator).count < 2
    }

    func change(_ make: @escaping @Sendable (UsersClient) async throws -> Void) {
        guard let client else { return }
        Task {
            do {
                try await make(client)
            } catch SystemChangeFailure.cancelled {
            } catch {
                problem = "\(error)"
            }
            await refresh()
        }
    }

    /// Changes the password of whoever's logged in, and says why it
    /// couldn't be.
    func changeOwnPassword(_ password: String, current: String) async -> String? {
        do {
            try await own?.setPassword(password, current: current)
            return nil
        } catch {
            return "\(error)"
        }
    }

    /// Changes someone's name, and the number of whoever's logged in.
    func setDetails(fullName: String, phoneNumber: String, of user: UserAccount) {
        guard fullName != user.fullName || phoneNumber != user.phoneNumber else { return }
        guard isOwn(user), let own else {
            return change { try await $0.setFullName(fullName, of: user) }
        }
        Task {
            do {
                try await own.setDetails(fullName: fullName, phoneNumber: phoneNumber)
            } catch {
                problem = "\(error)"
            }
            await refresh()
        }
    }

    func setPicture(_ file: URL, of user: UserAccount) {
        Task {
            guard let picture = await Task.detached(operation: { AccountPicture.make(from: file) }).value else {
                problem = "“\(file.lastPathComponent)” can't be a picture here. It takes a JPEG, or a PNG of less than a megabyte."
                return
            }
            change { try await $0.setPicture(picture, of: user) }
        }
    }
}

/// Users: who can log in, to change, add and remove.
struct UsersView: View {

    let model: UsersModel

    private enum Sheet: Identifiable {
        case add
        case user(UInt32)

        var id: String {
            switch self {
            case .add: "add"
            case let .user(id): "\(id)"
            }
        }
    }

    @State private var sheet: Sheet?

    var body: some View {
        Form {
            Section {
                ForEach(model.users) { user in
                    Button {
                        sheet = .user(user.id)
                    } label: {
                        HStack(spacing: 12) {
                            UserPicture(user: user, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(user.title + (user.id == model.current ? " (You)" : ""))
                                    .foregroundStyle(Color.primary)
                                Text(user.detail)
                                    .font(.footnote)
                                    .foregroundStyle(Color.secondary)
                            }
                            Spacer(minLength: 0)
                            if model.canChangeDetails(of: user) {
                                Image(systemName: "chevron.right")
                                    .font(.footnote)
                                    .foregroundStyle(Color.secondary)
                            }
                        }
                        .frame(minHeight: Metrics.minimumTarget + 8)
                        .contentShape(Rectangle())
                    }
                    .plainButton()
                    .disabled(!model.canChangeDetails(of: user))
                    .accessibilityIdentifier("user-\(user.name)")
                }
                if model.canChange {
                    Button("Add Someone…") { sheet = .add }
                        .accessibilityIdentifier("add-user")
                }
            } footer: {
                if model.hasRead, !model.users.contains(where: model.canChangeDetails) {
                    Text("This system doesn't have the accounts service, so accounts can't be changed here.")
                }
            }
        }
        .navigationTitle("Users")
        .task { await model.start() }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .add:
                NewUserSheet(model: model) { self.sheet = nil }
            case let .user(id):
                if let user = model.users.first(where: { $0.id == id }) {
                    UserSheet(user: user, model: model) { self.sheet = nil }
                }
            }
        }
        .alert("Couldn't Change That", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })
    }
}

/// Someone's picture, or the first letter of their name.
struct UserPicture: View {

    let user: UserAccount

    let size: CGFloat

    @State private var image: Image?

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.secondary.opacity(0.3))
            if let image {
                image
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                Text(user.title.prefix(1).uppercased())
                    .font(.system(size: size * 0.45, weight: .medium))
            }
        }
        .frame(width: size, height: size)
        .task(id: user) { await read() }
    }

    private func read() async {
        let file = user.picture
        let picture = await Task.detached { file.flatMap { Picture(contentsOf: $0) } }.value
        #if Native
        switch picture {
        case let .png(data): image = Image(pngData: data)
        case let .jpeg(jpeg): image = Image(pixels: jpeg.pixels, width: jpeg.width, height: jpeg.height, bytesPerRow: jpeg.width * 4)
        case nil: image = nil
        }
        #else
        _ = picture
        #endif
    }
}

// MARK: - Someone

/// Someone's account: their picture, name, password and what they may do.
private struct UserSheet: View {

    let user: UserAccount

    let model: UsersModel

    let done: () -> Void

    private enum Page {
        case account
        case password
        case removal
    }

    @State private var page = Page.account

    @State private var fullName = ""

    @State private var phoneNumber = ""

    @State private var isImporting = false

    var body: some View {
        Group {
            switch page {
            case .account:
                account
            case .password where model.isOwn(user):
                OwnPasswordForm(model: model) { page = .account }
            case .password:
                PasswordForm(user: user, isOwn: user.id == model.current) { change in
                    page = .account
                    if let change {
                        let user = user
                        model.change { try await $0.setPassword(change.password, of: user) }
                    }
                }
            case .removal:
                removal
            }
        }
        .onAppear {
            fullName = user.fullName
            phoneNumber = user.phoneNumber
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.png, .jpeg]) { result in
            if case let .success(file) = result {
                model.setPicture(file, of: user)
            }
        }
    }

    private var account: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        UserPicture(user: user, size: 64)
                        if model.canChange {
                            Button("Choose Picture…") { isImporting = true }
                                .accessibilityIdentifier("user-picture")
                        }
                        if model.canChange, user.picture != nil {
                            Button("Remove") {
                                let user = user
                                model.change { try await $0.setPicture(nil, of: user) }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    HStack {
                        Text("Name")
                        TextField("Name", text: $fullName)
                            .multilineTextAlignment(.trailing)
                            .onSubmit(save)
                            .accessibilityIdentifier("user-full-name")
                    }
                    .frame(minHeight: Metrics.minimumTarget)
                    if model.isOwn(user) {
                        HStack {
                            Text("Phone Number")
                            TextField("None", text: $phoneNumber)
                                .multilineTextAlignment(.trailing)
                                .onSubmit(save)
                                .accessibilityIdentifier("user-phone-number")
                        }
                        .frame(minHeight: Metrics.minimumTarget)
                    }
                    InfoRow(title: "Login Name", value: user.name)
                } footer: {
                    if let detailsProblem {
                        Text(detailsProblem)
                    }
                }
                Section {
                    ChoiceRow(title: "Password", value: passwordTitle) { page = .password }
                        .accessibilityIdentifier("user-password")
                    if model.canChange {
                        Toggle("Administrator", isOn: isAdministrator)
                            .frame(minHeight: Metrics.minimumTarget)
                            .disabled(model.isLastAdministrator(user))
                            .accessibilityIdentifier("user-administrator")
                    }
                } footer: {
                    if model.canChange {
                        Text(model.isLastAdministrator(user)
                            ? "Someone has to be an administrator, who can change what everyone shares, and nobody else is."
                            : "An administrator can change what everyone shares: the system, other people's accounts, and more.")
                    }
                }
                if user.id != model.current {
                    Section {
                        Button("Remove \(user.title)…") { page = .removal }
                            .disabled(model.isLastAdministrator(user))
                            .accessibilityIdentifier("user-remove")
                    }
                }
            }
            .navigationTitle(user.title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        save()
                        done()
                    }
                    .disabled(detailsProblem != nil)
                    .accessibilityIdentifier("user-done")
                }
            }
        }
    }

    private var removal: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Remove \(user.title)?")
                .font(.headline)
            Text("They can't log in any more. Their files can stay, in \(user.name)'s folder among the home folders, or be deleted with the account, which can't be undone.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
            HStack {
                Spacer()
                Button("Cancel") { page = .account }
                Button("Delete Files", role: .destructive) { remove(withFiles: true) }
                    .accessibilityIdentifier("user-remove-files")
                Button("Keep Files") { remove(withFiles: false) }
                    .accessibilityIdentifier("user-keep-files")
            }
        }
        .padding(Metrics.screenPadding)
        .frame(minWidth: 320)
    }

    private func remove(withFiles: Bool) {
        let user = user
        model.change { try await $0.remove(user, withFiles: withFiles) }
        done()
    }

    private var detailsProblem: String? {
        UserAccount.problem(withFullName: fullName) ?? UserAccount.problem(withPhoneNumber: phoneNumber)
    }

    private func save() {
        guard detailsProblem == nil else { return }
        model.setDetails(
            fullName: fullName.trimmingCharacters(in: .whitespaces),
            phoneNumber: phoneNumber.trimmingCharacters(in: .whitespaces), of: user
        )
    }

    private var passwordTitle: String {
        switch user.password {
        case .set: "Set"
        case .chosenAtLogin: "Chosen at Next Login"
        case .none: "None"
        }
    }

    private var isAdministrator: Binding<Bool> {
        Binding(get: { user.isAdministrator }, set: { isOne in
            let user = user
            model.change { try await $0.setAdministrator(isOne, user) }
        })
    }
}

// MARK: - A password

/// The password chosen, or `nil` for one that's chosen at the next login.
private struct PasswordChange {
    var password: String?
}

private struct PasswordForm: View {

    let user: UserAccount

    let isOwn: Bool

    let done: (PasswordChange?) -> Void

    @State private var password = ""

    @State private var again = ""

    @State private var isChosenAtLogin = false

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isOwn ? "Change Your Password" : "Change \(user.title)'s Password")
                .font(.headline)
            if !isOwn {
                Toggle("They choose it when they next log in", isOn: $isChosenAtLogin)
                    .accessibilityIdentifier("password-at-login")
            }
            if !isChosenAtLogin {
                PasswordFields(password: $password, again: $again)
                    .focused($isFocused)
            }
            HStack {
                Spacer()
                Button("Cancel") { done(nil) }
                Button("Change") { done(PasswordChange(password: isChosenAtLogin ? nil : password)) }
                    .disabled(!isChosenAtLogin && UserAccount.problem(withPassword: password, again: again) != nil)
                    .accessibilityIdentifier("password-done")
            }
        }
        .padding(Metrics.screenPadding)
        .frame(minWidth: 320)
        .onAppear { isFocused = true }
    }
}

/// A new password for whoever's logged in, who has to know the one they
/// have.
private struct OwnPasswordForm: View {

    let model: UsersModel

    let done: () -> Void

    @State private var current = ""

    @State private var password = ""

    @State private var again = ""

    @State private var isChanging = false

    @State private var problem: String?

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Change Your Password")
                .font(.headline)
            SecureField("Current Password", text: $current)
                .focused($isFocused)
                .accessibilityIdentifier("password-current")
            PasswordFields(password: $password, again: $again)
            if let problem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(Color.red)
                    .accessibilityIdentifier("password-problem")
            }
            HStack {
                Spacer()
                Button("Cancel", action: done)
                Button(isChanging ? "Changing…" : "Change", action: change)
                    .disabled(isChanging || UserAccount.problem(withPassword: password, again: again) != nil)
                    .accessibilityIdentifier("password-done")
            }
        }
        .padding(Metrics.screenPadding)
        .frame(minWidth: 320)
        .onAppear { isFocused = true }
    }

    private func change() {
        isChanging = true
        problem = nil
        Task {
            problem = await model.changeOwnPassword(password, current: current)
            isChanging = false
            if problem == nil {
                done()
            } else {
                current = ""
                isFocused = true
            }
        }
    }
}

/// A new password twice, and what's wrong with it so far.
private struct PasswordFields: View {

    @Binding var password: String

    @Binding var again: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SecureField("New Password", text: $password)
                .accessibilityIdentifier("password-new")
            SecureField("The Same Again", text: $again)
                .accessibilityIdentifier("password-again")
            Text(password.isEmpty ? " " : UserAccount.problem(withPassword: password, again: again) ?? " ")
                .font(.footnote)
                .foregroundStyle(Color.secondary)
        }
    }
}

// MARK: - Someone new

private struct NewUserSheet: View {

    let model: UsersModel

    let done: () -> Void

    @State private var fullName = ""

    @State private var name = ""

    /// Whether the login name's still the one made of the full name.
    @State private var isSuggested = true

    @State private var isAdministrator = false

    @State private var isChosenAtLogin = true

    @State private var password = ""

    @State private var again = ""

    private let taken = UserAccount.namesTaken

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $fullName)
                        .frame(minHeight: Metrics.minimumTarget)
                        .accessibilityIdentifier("new-full-name")
                    TextField("Login Name", text: Binding(get: { name }, set: {
                        isSuggested = isSuggested && $0 == name
                        name = $0
                    }))
                    .frame(minHeight: Metrics.minimumTarget)
                    .accessibilityIdentifier("new-name")
                } footer: {
                    Text(name.isEmpty ? "Their home folder has the login name, which can't be changed later." : UserAccount.problem(withName: name, taken: taken) ?? "Their home folder has the login name, which can't be changed later.")
                }
                Section {
                    Toggle("Administrator", isOn: $isAdministrator)
                        .frame(minHeight: Metrics.minimumTarget)
                        .accessibilityIdentifier("new-administrator")
                    Toggle("They Choose a Password at Login", isOn: $isChosenAtLogin)
                        .frame(minHeight: Metrics.minimumTarget)
                        .accessibilityIdentifier("new-password-at-login")
                    if !isChosenAtLogin {
                        PasswordFields(password: $password, again: $again)
                            .padding(.vertical, 6)
                    }
                }
            }
            .navigationTitle("Add Someone")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: done)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add)
                        .disabled(!isComplete)
                        .accessibilityIdentifier("new-done")
                }
            }
        }
        .onChange(of: fullName) { _, fullName in
            if isSuggested {
                name = UserAccount.suggestedName(for: fullName, taken: taken)
            }
        }
    }

    private var isComplete: Bool {
        UserAccount.problem(withName: name, taken: taken) == nil
            && (isChosenAtLogin || UserAccount.problem(withPassword: password, again: again) == nil)
    }

    private func add() {
        let name = name, fullName = fullName.trimmingCharacters(in: .whitespaces)
        let isAdministrator = isAdministrator, password = isChosenAtLogin ? nil : password
        model.change {
            try await $0.add(name: name, fullName: fullName, isAdministrator: isAdministrator, password: password)
        }
        done()
    }
}

#endif
