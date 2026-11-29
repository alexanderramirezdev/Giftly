//
//  ParentHomeView.swift
//  Giftly
//
//  The parent's main screen: Pip's greeting, one Add button, Coming Up and
//  People. Built as a NavigationSplitView for iPhone Duo: open (regular
//  width) the list sits left and the picked person or occasion right;
//  folded or in Split View (compact) it collapses into one stack. Size class
//  only, never device or orientation checks.
//

import SwiftUI
import SwiftData

/// What the right hand column shows when the Duo is open (or what's pushed
/// when it's folded).
enum HomeRoute: Hashable {
    case occasion(Occasion)
    case person(Person)
    case past
}

/// Detail screens call this before deleting what they show, so home can
/// clear the selection instead of showing a deleted item. Wrapped in an
/// Equatable struct: a bare closure in the environment can't be compared,
/// so SwiftUI would refresh every screen under it on each update.
struct HomeItemDeletedAction: Equatable {
    var handler: (PersistentIdentifier) -> Void = { _ in }

    func callAsFunction(_ id: PersistentIdentifier) { handler(id) }

    // The handler only clears home's selection; any two are interchangeable.
    static func == (lhs: Self, rhs: Self) -> Bool { true }
}

extension EnvironmentValues {
    @Entry var homeItemDeleted = HomeItemDeletedAction()
}

struct ParentHomeView: View {
    let onLock: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Query(sort: \Person.name) private var people: [Person]

    @State private var selection: HomeRoute?
    @State private var compactColumn: NavigationSplitViewColumn = .sidebar
    @State private var pendingDelete: HomeRoute?

    @State private var showingQuickAdd = false
    @State private var showingContactPicker = false
    @State private var showingScan = false
    @State private var showingTexts = false
    @State private var showingSettings = false
    @State private var showingNewPerson = false
    @State private var banner: String?

    // Size class drives everything: folded (and in Split View) the two
    // columns collapse into one stack; open, they sit side by side. No
    // device, orientation or screen checks, as Apple asks for iPhone Duo.
    var body: some View {
        NavigationSplitView(preferredCompactColumn: $compactColumn) {
            sidebar
                .navigationTitle("Pip")
                .toolbar { toolbarContent }
                .navigationSplitViewColumnWidth(min: 300, ideal: 340, max: 400)
        } detail: {
            NavigationStack {
                detail
            }
            // A new selection starts a fresh stack on the right.
            .id(selection)
            .environment(\.homeItemDeleted, HomeItemDeletedAction(handler: clearSelection(ifShowing:)))
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(isPresented: $showingQuickAdd) { QuickAddWishView() }
        .sheet(isPresented: $showingScan) { ScanListView() }
        .sheet(isPresented: $showingTexts) { ScanListView(source: .texts) }
        .sheet(isPresented: $showingSettings) { SettingsView() }
        .sheet(isPresented: $showingNewPerson) { PersonEditView(person: nil) }
        .background(contactPicker)
        .overlay(alignment: .top) { bannerView }
        .confirmationDialog(deleteTitle, isPresented: deleteDialogShown, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: confirmDelete)
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text(deleteMessage)
        }
        .onAppear(perform: selectDefaultIfRoomy)
        .onChange(of: horizontalSizeClass) { _, _ in selectDefaultIfRoomy() }
    }

    // MARK: Sidebar (home)

    @ViewBuilder
    private var sidebar: some View {
        if people.isEmpty {
            HomeEmptyState(onAdd: { showingQuickAdd = true },
                           onImport: { showingContactPicker = true },
                           onScan: { showingScan = true })
                .background(homeScene)
        } else {
            homeList
        }
    }

    private var homeList: some View {
        List(selection: $selection) {
            Section {
                PipGreetingRow(next: upcomingOccasions.first)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                addButton
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 8, trailing: 4))
            }

            if !upcomingOccasions.isEmpty {
                Section {
                    ForEach(upcomingOccasions, id: \.persistentModelID) { occasion in
                        occasionRow(occasion)
                    }
                } header: {
                    GiftlySectionHeader(title: "Coming Up", systemImage: "calendar")
                }
            }

            Section {
                ForEach(people, id: \.persistentModelID) { person in
                    personRow(person)
                }
            } header: {
                GiftlySectionHeader(title: "People", systemImage: "person.2")
            }

            if pastCount > 0 {
                Section {
                    pastEventsRow
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(homeScene)
    }

    /// The living seasonal scene: home only.
    private var homeScene: some View {
        ZStack {
            GiftlyTheme.background
            GiftlyAtmosphereView(season: nil, giftFullness: atmosphereFullness)
        }
        .ignoresSafeArea()
    }

    /// The one big add button. Everything else lives in the + menu.
    private var addButton: some View {
        Button {
            Haptics.tap()
            showingQuickAdd = true
        } label: {
            Label("Add a Gift Idea", systemImage: "plus")
        }
        .buttonStyle(GiftlyPrimaryButtonStyle())
    }

    private func occasionRow(_ occasion: Occasion) -> some View {
        let route: HomeRoute = .occasion(occasion)
        return NavigationLink(value: route) {
            UpcomingRow(occasion: occasion, showsChevron: false)
                .padding(.vertical, 4)
        }
        .listRowBackground(rowBackground(route))
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                pendingDelete = route
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .tint(.red)
        }
    }

    private func personRow(_ person: Person) -> some View {
        let route: HomeRoute = .person(person)
        return NavigationLink(value: route) {
            PersonRow(person: person, showsChevron: false)
                .padding(.vertical, 4)
        }
        .listRowBackground(rowBackground(route))
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                pendingDelete = route
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .tint(.red)
        }
    }

    /// Past events live behind one row, not listed out on the home screen.
    private var pastEventsRow: some View {
        let count: Int = pastCount
        let noun: String = count == 1 ? "event" : "events"
        return NavigationLink(value: HomeRoute.past) {
            HStack(spacing: 12) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Past Events")
                        .font(.body.weight(.semibold))
                    Text("\(count) \(noun), with what you gave")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
        .listRowBackground(rowBackground(.past))
    }

    /// Solid rows over the scene so text keeps full contrast. The selected
    /// row (open Duo) gets a soft brand tint.
    private func rowBackground(_ route: HomeRoute) -> some View {
        let isSelected: Bool = selection == route && horizontalSizeClass == .regular
        return ZStack {
            GiftlyTheme.card
            if isSelected { GiftlyTheme.cranberry.opacity(0.14) }
        }
    }

    // MARK: Detail (right column)

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .occasion(let occasion) where !occasion.isDeleted:
            OccasionDetailView(occasion: occasion)
        case .person(let person) where !person.isDeleted:
            PersonDetailView(person: person)
        case .past:
            PastEventsView()
        default:
            HomeDetailPlaceholder(hasPeople: !people.isEmpty,
                                  onAdd: { showingQuickAdd = true })
        }
    }

    /// Open Duo with nothing picked: show the next occasion instead of a
    /// blank right side. Folded, nothing is picked for you.
    private func selectDefaultIfRoomy() {
        guard horizontalSizeClass == .regular, selection == nil else { return }
        if let next = upcomingOccasions.first {
            selection = .occasion(next)
        } else if let first = people.first {
            selection = .person(first)
        }
    }

    private func clearSelection(ifShowing id: PersistentIdentifier) {
        switch selection {
        case .occasion(let occasion) where occasion.persistentModelID == id:
            selection = nil
        case .person(let person) where person.persistentModelID == id:
            selection = nil
        default:
            break
        }
    }

    // MARK: Deleting from home

    private var deleteDialogShown: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { shown in if !shown { pendingDelete = nil } }
        )
    }

    private var deleteTitle: String {
        switch pendingDelete {
        case .occasion(let occasion): return "Delete \(occasion.title)?"
        case .person(let person): return "Delete \(person.firstName)?"
        default: return "Delete?"
        }
    }

    private var deleteMessage: String {
        switch pendingDelete {
        case .person: return "Their occasions and gift ideas are deleted too."
        default: return "Its gift ideas are deleted too."
        }
    }

    private func confirmDelete() {
        guard let route = pendingDelete else { return }
        pendingDelete = nil
        switch route {
        case .occasion(let occasion):
            clearSelection(ifShowing: occasion.persistentModelID)
            withAnimation { context.delete(occasion) }
        case .person(let person):
            // Also let go of any of their occasions that's open on the right.
            if case .occasion(let open) = selection, open.person == person {
                selection = nil
            }
            clearSelection(ifShowing: person.persistentModelID)
            withAnimation { context.delete(person) }
        case .past:
            return
        }
        try? context.save()
        Haptics.success()
    }

    private var pastCount: Int {
        var n = 0
        for person in people {
            for o in person.occasions ?? [] where o.belongsInPast { n += 1 }
        }
        return n
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { showingSettings = true } label: {
                Label("Settings", systemImage: "gearshape")
            }
        }
        if AppSession.kidModeEnabled {
            ToolbarItem(placement: .topBarLeading) {
                Button { onLock() } label: {
                    Label("Kid mode", systemImage: "lock")
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            addMenu
        }
    }

    private var addMenu: some View {
        Menu {
            Button { showingNewPerson = true } label: {
                Label("Add Someone", systemImage: "person.badge.plus")
            }
            Button { showingQuickAdd = true } label: {
                Label("Add a Gift Idea", systemImage: "gift")
            }
            Divider()
            Button { showingScan = true } label: {
                Label("Scan a Paper List", systemImage: "doc.viewfinder")
            }
            Button { showingTexts = true } label: {
                Label("From a Text Message", systemImage: "message")
            }
            Button { showingContactPicker = true } label: {
                Label("Import from Contacts", systemImage: "person.crop.circle.badge.plus")
            }
        } label: {
            Label("Add", systemImage: "plus")
        }
    }

    private var contactPicker: some View {
        ContactPickerPresenter(isPresented: $showingContactPicker) { contacts in
            let result = ContactImporter.importContacts(contacts, into: context, existing: people)
            showBanner(for: result)
        }
    }

    @ViewBuilder
    private var bannerView: some View {
        if let banner {
            Text(banner)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule().fill(GiftlyTheme.card))
                .overlay(Capsule().stroke(GiftlyTheme.cardStroke, lineWidth: 1))
                .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    /// How full the gift stack looks: fraction of the nearest occasion picked.
    private var atmosphereFullness: Double {
        guard let next = upcomingOccasions.first, next.wishCount > 0 else { return 1.0 }
        return Double(next.sortedWishesPicked) / Double(next.wishCount)
    }

    /// Next 5 dated occasions. Written as typed steps: as one chained
    /// expression it timed out the type checker.
    private var upcomingOccasions: [Occasion] {
        var all: [Occasion] = []
        for person in people {
            all.append(contentsOf: person.occasions ?? [])
        }
        // Undated catch all wishlists aren't "coming up".
        let dated: [Occasion] = all.filter { (o: Occasion) -> Bool in
            o.kind != .justBecause && o.daysUntilNext >= 0
        }
        let sorted: [Occasion] = dated.sorted { (a: Occasion, b: Occasion) -> Bool in
            a.daysUntilNext < b.daysUntilNext
        }
        return Array(sorted.prefix(5))
    }

    private func showBanner(for result: ContactImporter.Result) {
        var parts: [String] = []
        if result.added > 0 {
            let noun: String = result.added == 1 ? "person" : "people"
            parts.append("added \(result.added) \(noun)")
        }
        if result.updated > 0 {
            parts.append("updated \(result.updated)")
        }
        if result.occasions > 0 {
            let noun: String = result.occasions == 1 ? "date" : "dates"
            parts.append("found \(result.occasions) \(noun)")
        }
        guard !parts.isEmpty else { return }
        Haptics.success()
        let message: String = Workshop.elfName + " " + parts.joined(separator: ", ")
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            banner = message
        }
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            withAnimation(.easeOut(duration: 0.3)) { banner = nil }
        }
    }
}

// MARK: - Right column with nothing picked

struct HomeDetailPlaceholder: View {
    let hasPeople: Bool
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            ElfView(pose: .idle, size: 96)
                .accessibilityHidden(true)
            Text(hasPeople ? "Pick Someone or an Occasion" : "Nothing Here Yet")
                .font(.workshop(22, weight: .bold))
                .multilineTextAlignment(.center)
            Text(hasPeople
                 ? "Their wishes and prices show up here."
                 : "Add a gift idea and \(Workshop.elfName) sets up the rest.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if !hasPeople {
                Button(action: onAdd) {
                    Label("Add a Gift Idea", systemImage: "plus")
                }
                .buttonStyle(GiftlyPrimaryButtonStyle())
                .frame(maxWidth: 320)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .giftlyBackground()
    }
}

// MARK: - Pip's greeting

/// Pip with one short, useful line about what's next. Written from the data
/// with fixed templates: the on-device model produced fact dumps here, so it
/// stays out of this spot.
struct PipGreetingRow: View {
    let next: Occasion?

    @Environment(GiftIntelligence.self) private var brain
    @State private var spoken: String?
    @State private var cheering = false

    /// Pip is the star of the home screen, not a footnote.
    private let pipSize: CGFloat = 104

    var body: some View {
        PipSays(text: spoken ?? template, pose: cheering ? .cheering : pose, elfSize: pipSize) {
            // Tap Pip and he cheers.
            Haptics.soft()
            cheering = true
            Task {
                try? await Task.sleep(for: .seconds(1.6))
                cheering = false
            }
        }
        .animation(.easeInOut(duration: 0.35), value: spoken)
        .task(id: template) {
            // The template is correct on its own and shows instantly. Pip's
            // on device rewrite replaces it only if it keeps every fact.
            spoken = nil
            let line: String = await brain.pipVoice(template, keep: keepTokens)
            spoken = line
        }
    }

    // MARK: What Pip says

    private var name: String { next?.person?.firstName ?? "" }

    private var what: String {
        guard let o = next else { return "" }
        if o.kind == .birthday, !name.isEmpty { return name + "'s birthday" }
        return o.title
    }

    private var when: String {
        guard let o = next else { return "" }
        let d = o.daysUntilNext
        if d == 0 { return "today" }
        if d == 1 { return "tomorrow" }
        return "in \(d) days"
    }

    private var template: String {
        guard let o = next else {
            return "Add a birthday or holiday and I'll count down for you. Got a list for Santa? I can scan it."
        }
        if o.hasBudget && o.committedTotalCents > o.budgetCents {
            let over: Int = (o.committedTotalCents - o.budgetCents) / 100
            return "\(what) is $\(over) over budget. Want to swap something cheaper?"
        }
        if o.wishCount == 0 {
            return "\(what) is \(when) and the list is empty. I can suggest some ideas."
        }
        if o.boughtCount == o.wishCount {
            return "Everything for \(what) is bought. Nice work!"
        }
        if o.sortedWishesPicked == 0 {
            return "\(what) is \(when). Nothing's picked yet, so let's choose a gift."
        }
        let left: Int = o.wishCount - o.boughtCount
        let noun: String = left == 1 ? "gift" : "gifts"
        return "\(what) is \(when). \(left) \(noun) left to buy."
    }

    /// Facts the rewrite must keep word for word (numbers are checked too).
    private var keepTokens: [String] {
        var tokens: [String] = []
        if !name.isEmpty { tokens.append(name) }
        return tokens
    }

    private var pose: ElfPose {
        guard let o = next else { return .idle }
        if o.wishCount > 0 && o.boughtCount == o.wishCount { return .cheering }
        if o.daysUntilNext == 0 { return .cheering }
        return .idle
    }

}

// MARK: - Rows

struct UpcomingRow: View {
    let occasion: Occasion
    /// Off inside a List row (the List draws its own chevron).
    var showsChevron: Bool = true

    private var boxKind: OccasionKind { occasion.kind }

    var body: some View {
        HStack(spacing: 12) {
            // A wrapped gift in their color that livens up as the date nears.
            GiftBoxMark(color: boxColor, stage: boxStage, size: 40, seed: boxSeed, kind: boxKind)

            VStack(alignment: .leading, spacing: 3) {
                Text(occasion.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(statusLine)
                    .font(.subheadline)
                    .foregroundStyle(statusColor)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if occasion.hasBudget {
                Text(budgetText)
                    .font(.footnote.monospacedDigit().weight(.semibold))
                    .foregroundStyle(pillColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(pillBackground))
                    .fixedSize()
            }
            if showsChevron {
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
            }
        }
    }

    /// "Tomorrow · no wishes yet" / "in 3 days · 1 of 2 picked"
    private var statusLine: String {
        let d = occasion.daysUntilNext
        let when: String
        if d == 0 { when = "Today" }
        else if d == 1 { when = "Tomorrow" }
        else { when = "In \(d) days" }
        let progress: String
        if occasion.wishCount == 0 { progress = "no wishes yet" }
        else if occasion.boughtCount == occasion.wishCount { progress = "all bought" }
        else if occasion.sortedWishesPicked == 0 { progress = "nothing picked yet" }
        else { progress = "\(occasion.sortedWishesPicked) of \(occasion.wishCount) picked" }
        return "\(when) · \(progress)"
    }

    private var overBudget: Bool { occasion.committedTotalCents > occasion.budgetCents }

    // Precomputed so the view body stays cheap for the type checker.
    private var boxColor: Color {
        let hex: String = occasion.person?.colorHex ?? "#C0392B"
        return Color(hex: hex)
    }
    private var boxStage: GiftStage { GiftStage.forDays(occasion.daysUntilNext) }
    private var boxSeed: Double {
        let n: Int = occasion.title.utf8.count % 9
        return Double(n) * 0.7
    }
    private var statusColor: Color {
        if occasion.needsAttention { return Color.orange }
        return Color.secondary
    }
    private var pillColor: Color {
        if overBudget { return Color.red }
        return GiftlyTheme.evergreen
    }
    private var pillBackground: Color { pillColor.opacity(0.10) }

    private var budgetText: String {
        "$\(occasion.committedTotalCents / 100) / $\(occasion.budgetCents / 100)"
    }
}

struct PersonRow: View {
    let person: Person
    /// Off inside a List row (the List draws its own chevron).
    var showsChevron: Bool = true

    var body: some View {
        HStack(spacing: 12) {
            PersonAvatar(person: person, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                if !person.relationship.isEmpty {
                    Text(person.relationship).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if showsChevron {
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
            }
        }
    }

}


// MARK: - Warm empty state (first run)

struct HomeEmptyState: View {
    let onAdd: () -> Void
    var onImport: () -> Void = {}
    var onScan: () -> Void = {}
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            ElfView(pose: .cheering, size: 110)
            .scaleEffect(appeared ? 1 : 0.6)
            .opacity(appeared ? 1 : 0)

            VStack(spacing: 8) {
                Text("Let's make gifting easy")
                    .font(.title2.bold())
                Text("Hi, I'm \(Workshop.elfName). Tell me who you shop for and I'll keep every wish and the best price in one calm place.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 12)

            Button {
                Haptics.tap()
                onAdd()
            } label: {
                Label("Add a gift idea", systemImage: "plus")
            }
            .buttonStyle(GiftlyPrimaryButtonStyle())
            .frame(maxWidth: 360)
            .padding(.top, 4)
            .opacity(appeared ? 1 : 0)

            HStack(spacing: 20) {
                Button {
                    Haptics.tap()
                    onScan()
                } label: {
                    Label("Scan a wish list", systemImage: "doc.viewfinder")
                        .font(.body.weight(.semibold))
                }
                Button {
                    Haptics.tap()
                    onImport()
                } label: {
                    Label("Import contacts", systemImage: "person.crop.circle.badge.plus")
                        .font(.body.weight(.semibold))
                }
            }
            .opacity(appeared ? 1 : 0)

            Spacer()
            Spacer()
        }
        .padding(32)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { appeared = true }
        }
    }
}

// MARK: - Attention nudge row

struct AttentionNudge: View {
    let occasion: Occasion

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: occasion.kind.symbol)
                .foregroundStyle(.orange)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(occasion.title).font(.body.weight(.semibold))
                Text(nudgeLine).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
    }

    private var nudgeLine: String {
        let d = occasion.daysUntilNext
        let when: String
        if d == 0 { when = "is today" }
        else if d == 1 { when = "is tomorrow" }
        else { when = "in \(d) days" }
        if occasion.wishCount == 0 {
            return "\(when) · no wishes added yet"
        }
        return "\(when) · nothing picked yet"
    }
}
