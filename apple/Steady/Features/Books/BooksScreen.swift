import SwiftUI
import SwiftData
import PhotosUI

/// Books: what you're reading, want to read and have finished.
/// Covers come from an upload or from Open Library (when you add a book by searching).
struct BooksScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \Book.sortIndex, order: .reverse) private var books: [Book]
    @AppStorage("books.shelf") private var shelfRaw = BookStatus.reading.rawValue
    @State private var adding = false
    @State private var editing: Book?
    @State private var search = ""

    private var shelf: BookStatus { BookStatus(rawValue: shelfRaw) ?? .reading }

    private var shown: [Book] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        let list = books.filter { $0.status == shelf && (q.isEmpty || $0.title.lowercased().contains(q) || $0.author.lowercased().contains(q)) }
        switch shelf {
        case .reading: return list
        case .want: return list.sorted { $0.sortIndex < $1.sortIndex }
        case .done: return list.sorted { ($0.finishedAt ?? .distantPast, $0.sortIndex) > ($1.finishedAt ?? .distantPast, $1.sortIndex) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                header
                stats
                shelfTabs
                if books.count > 6 { searchField }
                if shown.isEmpty {
                    EmptyState(icon: shelf.symbol, title: search.isEmpty ? shelf.title : "No matches",
                               message: search.isEmpty ? emptyText : "No book on this shelf matches your search.", tint: tint(shelf))
                } else if shelf == .reading {
                    VStack(spacing: Space.m) {
                        ForEach(shown) { b in ReadingCard(book: b) { editing = b } }
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: gridMin, maximum: 180), spacing: Space.l, alignment: .top)], spacing: Space.xl) {
                        ForEach(shown) { b in
                            Button { editing = b } label: { BookTile(book: b) }
                                .buttonStyle(PressableStyle(scale: 0.97))
                                .contextMenu { tileMenu(b) }
                        }
                    }
                }
            }
            .animation(Motion.snappy, value: shown.map(\.uid))
            .padding(.horizontal, pad)
            .padding(.vertical, Space.l)
            .padding(.bottom, 90)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background)
        #if os(iOS)
        .navigationTitle("Books")
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(isPresented: $adding) { AddBookSheet(shelf: shelf) { b in shelfRaw = b.status.rawValue } }
        .sheet(item: $editing) { BookEditorSheet(book: $0) }
    }

    private var pad: CGFloat {
        #if os(iOS)
        Space.l
        #else
        Space.xl
        #endif
    }
    private var gridMin: CGFloat {
        #if os(iOS)
        100
        #else
        130
        #endif
    }

    private var emptyText: String {
        switch shelf {
        case .reading: "Nothing open right now. Pick something from Want to Read, or add a book."
        case .want: "Your reading list is empty. Add books you’d like to read next."
        case .done: "Finished books rest here, with your rating and notes."
        }
    }

    private func tint(_ s: BookStatus) -> Color {
        switch s {
        case .reading: Brand.saffron
        case .want: Palette.info
        case .done: Palette.success
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Books").font(.display)
                Text("One page at a time.").font(.subheadline).foregroundStyle(Palette.inkSecondary)
            }
            Spacer()
            Button { adding = true } label: {
                Label("Add Book", systemImage: "plus").font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 34)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(Palette.accent)
            .keyboardShortcut("n", modifiers: [.command, .option])
        }
    }

    private var stats: some View {
        let year = Calendar.current.component(.year, from: .now)
        let reading = books.filter { $0.status == .reading }.count
        let finished = books.filter { $0.status == .done && $0.finishedAt.map { Calendar.current.component(.year, from: $0) == year } == true }.count
        let pages = books.reduce(0) { $0 + ($1.status == .done ? $1.totalPages : $1.status == .reading ? $1.currentPage : 0) }
        return HStack(spacing: Space.m) {
            statTile("\(reading)", "reading now", "book.fill", Brand.saffron)
            statTile("\(finished)", "finished in \(String(year))", "checkmark.seal.fill", Palette.success)
            statTile(pages.formatted(), "pages read", "doc.text.fill", Palette.info)
        }
    }

    private func statTile(_ v: String, _ l: String, _ icon: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).font(.caption.weight(.semibold)).foregroundStyle(tint)
            Text(v).font(.title2.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(l).font(.caption).foregroundStyle(Palette.inkSecondary).lineLimit(1)
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: .rect(cornerRadius: Radius.l, style: .continuous))
    }

    private var shelfTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(BookStatus.allCases) { s in
                    let on = s == shelf
                    Button { withMotion(Motion.snappy) { shelfRaw = s.rawValue }; SoundFX.shared.play(.tap) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: s.symbol).foregroundStyle(on ? Palette.background : tint(s))
                            Text(s.title)
                            Text("\(books.filter { $0.status == s }.count)").monospacedDigit().opacity(0.6)
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 14).frame(height: 36)
                        .foregroundStyle(on ? Palette.background : Palette.inkSecondary)
                        .background(on ? Palette.ink : Palette.fill, in: Capsule())
                    }
                    .buttonStyle(PressableStyle(scale: 0.96))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(Palette.inkSecondary)
            TextField("Search your books", text: $search).textFieldStyle(.plain)
            if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(Palette.inkTertiary) }
        }
        .padding(.horizontal, Space.m).frame(height: 38)
        .background(Palette.card, in: .rect(cornerRadius: Radius.m, style: .continuous))
    }

    @ViewBuilder private func tileMenu(_ b: Book) -> some View {
        ForEach(BookStatus.allCases.filter { $0 != b.status }) { s in
            Button { withMotion(Motion.snappy) { BookActions.move(b, to: s, app: app) } } label: { Label("Move to \(s.short)", systemImage: s.symbol) }
        }
        Divider()
        Button(role: .destructive) { BookActions.delete(b, context: context) } label: { Label("Delete", systemImage: "trash") }
    }
}

// MARK: - Actions

@MainActor
enum BookActions {
    static func move(_ b: Book, to s: BookStatus, app: AppModel?) {
        let today = Calendar.current.startOfDay(for: .now)
        let wasDone = b.status == .done
        b.status = s
        b.sortIndex = Date().timeIntervalSince1970
        switch s {
        case .reading:
            if b.startedAt == nil { b.startedAt = today }
            b.finishedAt = nil
        case .want:
            b.startedAt = nil; b.finishedAt = nil; b.currentPage = 0; b.percent = 0
        case .done:
            if b.startedAt == nil { b.startedAt = today }
            if b.finishedAt == nil { b.finishedAt = today }
            if b.totalPages > 0 { b.currentPage = b.totalPages }
            b.percent = 100
            if !wasDone { app?.celebrate(.bookFinished(b.title)) }
        }
    }

    static func delete(_ b: Book, context: ModelContext) {
        if let c = b.coverID { MediaStore.shared.trashCloud(b.coverPath); MediaStore.shared.removeLocal(c) }
        withMotion(Motion.snappy) { context.delete(b) }
        SoundFX.shared.play(.uncheck)
    }

    /// Move progress by pages (or 5 % steps when the page count is unknown); finishes at the end.
    static func step(_ b: Book, by delta: Int, app: AppModel) {
        if b.totalPages > 0 {
            b.currentPage = max(0, min(b.totalPages, b.currentPage + delta))
            if b.currentPage >= b.totalPages { move(b, to: .done, app: app) } else { SoundFX.shared.play(.tap) }
        } else {
            b.percent = max(0, min(100, b.percent + (delta > 0 ? 5 : -5)))
            if b.percent >= 100 { move(b, to: .done, app: app) } else { SoundFX.shared.play(.tap) }
        }
    }
}

// MARK: - Pieces

/// A book cover: uploaded picture, then web cover, then a generated one in Karma's colours.
struct BookCover: View {
    let title: String
    let author: String
    let coverID: String?
    let coverPath: String?
    let coverURL: String?
    var width: CGFloat? = nil

    init(book: Book, width: CGFloat? = nil) {
        title = book.title; author = book.author; coverID = book.coverID; coverPath = book.coverPath; coverURL = book.coverURL; self.width = width
    }
    init(title: String, author: String, coverURL: String?, width: CGFloat? = nil) {
        self.title = title; self.author = author; coverID = nil; coverPath = nil; self.coverURL = coverURL; self.width = width
    }

    var body: some View {
        Group {
            if let coverID {
                MediaImage(id: coverID, path: coverPath, placeholderIcon: "book.closed")
            } else if let s = coverURL, let url = URL(string: s) {
                AsyncImage(url: url, transaction: Transaction(animation: Motion.crossFade)) { phase in
                    if let img = phase.image { img.resizable().scaledToFill() } else if case .failure = phase { generated } else { Palette.fill }
                }
            } else {
                generated
            }
        }
        .aspectRatio(2 / 3, contentMode: .fit)
        .frame(width: width)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 3, bottomTrailingRadius: 7, topTrailingRadius: 7, style: .continuous))
        .overlay(alignment: .leading) {
            LinearGradient(colors: [.black.opacity(0.18), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 6)
        }
        .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
        .accessibilityHidden(true)
    }

    private var generated: some View {
        let hues = ["4A6B12", "B5652B", "2F7FA6", "7E5BA6", "C2412D", "2F8F5B", "8C7B62", "C9912A"]
        let h = title.unicodeScalars.reduce(UInt32(0)) { ($0 &* 31) &+ $1.value }
        return ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(hex: hues[Int(h % UInt32(hues.count))]).opacity(0.92), Color(hex: hues[Int(h % UInt32(hues.count))])],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading) {
                Text(title.isEmpty ? "Untitled" : title).font(.system(size: 15, weight: .semibold, design: .serif)).lineLimit(5).minimumScaleFactor(0.5)
                Spacer(minLength: 0)
                if !author.isEmpty { Text(author).font(.system(size: 10)).lineLimit(1).opacity(0.85) }
            }
            .foregroundStyle(Color(hex: "FBF7EC"))
            .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 12)
        }
    }
}

struct BookTile: View {
    let book: Book
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            BookCover(book: book).padding(.bottom, 6)
            Text(book.title.isEmpty ? "Untitled" : book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink).lineLimit(2)
                .multilineTextAlignment(.leading)
            if !book.author.isEmpty { Text(book.author).font(.caption).foregroundStyle(Palette.inkSecondary).lineLimit(1) }
            if book.status == .done && book.rating > 0 { Stars(value: book.rating, size: 10) }
            if book.status == .want && book.totalPages > 0 { Text("\(book.totalPages) pages").font(.caption).foregroundStyle(Palette.inkSecondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Stars: View {
    var value: Int
    var size: CGFloat = 14
    var onChange: ((Int) -> Void)? = nil
    var body: some View {
        HStack(spacing: onChange == nil ? 1 : 6) {
            ForEach(1...5, id: \.self) { n in
                let img = Image(systemName: n <= value ? "star.fill" : "star").font(.system(size: size, weight: .semibold)).foregroundStyle(Brand.saffron)
                if let onChange {
                    Button { onChange(value == n ? 0 : n); SoundFX.shared.play(.tap) } label: { img.frame(width: size + 14, height: size + 14) }
                        .buttonStyle(PressableStyle(scale: 0.85))
                        .accessibilityLabel("\(n) star\(n > 1 ? "s" : "")")
                } else { img }
            }
        }
        .accessibilityElement(children: onChange == nil ? .ignore : .contain)
        .accessibilityLabel(onChange == nil ? "\(value) of 5 stars" : "Rating")
    }
}

struct ProgressBar: View {
    var value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.fill)
                Capsule().fill(LinearGradient(colors: [Brand.saffron, Brand.saffronDeep], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(0, g.size.width * value))
            }
        }
        .frame(height: 8)
        .animation(Motion.gentle, value: value)
        .accessibilityElement()
        .accessibilityValue("\(Int(value * 100)) percent")
    }
}

struct ReadingCard: View {
    @Bindable var book: Book
    var onOpen: () -> Void
    @Environment(AppModel.self) private var app
    @State private var pageText = ""
    @FocusState private var pageFocused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Space.l) {
            Button(action: onOpen) { BookCover(book: book, width: coverWidth) }.buttonStyle(PressableStyle(scale: 0.97))
            VStack(alignment: .leading, spacing: Space.m) {
                Button(action: onOpen) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(book.title.isEmpty ? "Untitled" : book.title).font(.title3.weight(.semibold)).fontDesign(.serif).foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.leading).lineLimit(2)
                        if !book.author.isEmpty { Text(book.author).font(.subheadline).foregroundStyle(Palette.inkSecondary) }
                    }
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 6) {
                    ProgressBar(value: book.progress)
                    HStack {
                        Text(book.totalPages > 0 ? "Page \(book.currentPage) of \(book.totalPages)" : "Progress")
                        Spacer()
                        Text("\(Int((book.progress * 100).rounded()))%").fontWeight(.semibold).foregroundStyle(Brand.saffronDeep)
                    }
                    .font(.caption).monospacedDigit().foregroundStyle(Palette.inkSecondary)
                }
                HStack(spacing: Space.s) {
                    HStack(spacing: 0) {
                        Button { BookActions.step(book, by: -10, app: app) } label: { Image(systemName: "minus").frame(width: 30, height: 30) }
                            .accessibilityLabel(book.totalPages > 0 ? "Back 10 pages" : "Back 5 percent")
                        Text(book.totalPages > 0 ? "10 pages" : "5%").font(.caption).foregroundStyle(Palette.inkSecondary).frame(minWidth: 54)
                        Button { BookActions.step(book, by: 10, app: app) } label: { Image(systemName: "plus").frame(width: 30, height: 30) }
                            .accessibilityLabel(book.totalPages > 0 ? "Forward 10 pages" : "Forward 5 percent")
                    }
                    .buttonStyle(.plain)
                    .background(Palette.fill, in: .rect(cornerRadius: 9, style: .continuous))
                    TextField(book.totalPages > 0 ? "Page" : "%", text: $pageText)
                        .textFieldStyle(.plain)
                        .focused($pageFocused)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                        .onSubmit(setPage)
                        .padding(.horizontal, 8).frame(width: 64, height: 30)
                        .background(Palette.background, in: .rect(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline))
                        .accessibilityLabel(book.totalPages > 0 ? "Current page" : "Percent read")
                        .onChange(of: pageFocused) { _, f in if !f { setPage() } }
                    Spacer(minLength: 0)
                    Button { withMotion(Motion.snappy) { BookActions.move(book, to: .done, app: app) } } label: {
                        Label("Finished", systemImage: "checkmark.circle").font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
                if let s = book.startedAt {
                    Text("Started \(s.formatted(.dateTime.day().month(.abbreviated)))").font(.caption).foregroundStyle(Palette.inkTertiary)
                }
            }
        }
        .padding(Space.l)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card + 4, style: .continuous))
    }

    private var coverWidth: CGFloat {
        #if os(iOS)
        82
        #else
        104
        #endif
    }

    private func setPage() {
        guard let n = Int(pageText.filter(\.isNumber)) else { pageText = ""; return }
        if book.totalPages > 0 {
            book.currentPage = min(book.totalPages, n)
            if book.currentPage >= book.totalPages { BookActions.move(book, to: .done, app: app) } else { SoundFX.shared.play(.tap) }
        } else {
            book.percent = Double(min(100, n))
            if book.percent >= 100 { BookActions.move(book, to: .done, app: app) } else { SoundFX.shared.play(.tap) }
        }
        pageText = ""
    }
}

// MARK: - Adding a book

struct FoundBook: Identifiable, Sendable {
    var id: String
    var title: String
    var author: String
    var pages: Int
    var coverURL: String?
    var year: Int?
}

enum OpenLibrary {
    /// Searches Open Library. Only the search text is sent.
    static func search(_ q: String) async throws -> [FoundBook] {
        var c = URLComponents(string: "https://openlibrary.org/search.json")!
        c.queryItems = [URLQueryItem(name: "q", value: q),
                        URLQueryItem(name: "fields", value: "key,title,author_name,number_of_pages_median,cover_i,first_publish_year"),
                        URLQueryItem(name: "limit", value: "8")]
        var req = URLRequest(url: c.url!)
        req.setValue("Karma (hello@sumitwagh.com)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 12
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        struct Doc: Decodable { var key: String; var title: String?; var author_name: [String]?; var number_of_pages_median: Int?; var cover_i: Int?; var first_publish_year: Int? }
        struct Out: Decodable { var docs: [Doc] }
        let out = try JSONDecoder().decode(Out.self, from: data)
        return out.docs.compactMap { d in
            guard let t = d.title else { return nil }
            return FoundBook(id: d.key, title: t, author: (d.author_name ?? []).prefix(2).joined(separator: ", "),
                             pages: max(0, d.number_of_pages_median ?? 0),
                             coverURL: d.cover_i.map { "https://covers.openlibrary.org/b/id/\($0)-L.jpg" }, year: d.first_publish_year)
        }
    }
}

struct AddBookSheet: View {
    var shelf: BookStatus
    var onAdded: (Book) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @State private var status: BookStatus = .want
    @State private var query = ""
    @State private var results: [FoundBook] = []
    @State private var searching = false
    @State private var failed = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Shelf", selection: $status) { ForEach(BookStatus.allCases) { Text($0.short).tag($0) } }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                Section {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(Palette.inkSecondary)
                        TextField("Title, author or ISBN", text: $query).textFieldStyle(.plain).focused($focused)
                            .autocorrectionDisabled()
                        if searching { ProgressView().controlSize(.small) }
                    }
                } footer: {
                    if failed { Text("Search isn’t available right now (offline?). Add the book by hand below.") }
                }
                if !results.isEmpty {
                    Section("Results") {
                        ForEach(results) { r in
                            Button { add(title: r.title, author: r.author, pages: r.pages, coverURL: r.coverURL) } label: {
                                HStack(spacing: Space.m) {
                                    BookCover(title: r.title, author: r.author, coverURL: r.coverURL, width: 40)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(r.title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink).lineLimit(2)
                                        Text([r.author, r.year.map(String.init) ?? "", r.pages > 0 ? "\(r.pages) pages" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                            .font(.caption).foregroundStyle(Palette.inkSecondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "plus.circle.fill").foregroundStyle(Palette.accent)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else if query.count >= 3 && !searching && !failed {
                    Section { Text("No matches. Try fewer words, or add it by hand.").font(.footnote).foregroundStyle(Palette.inkSecondary) }
                }
                Section {
                    Button { add(title: query.trimmingCharacters(in: .whitespaces).isEmpty ? "New book" : query.trimmingCharacters(in: .whitespaces), author: "", pages: 0, coverURL: nil) } label: {
                        Label(query.isEmpty ? "Add by Hand" : "Add “\(query.trimmingCharacters(in: .whitespaces))” by Hand", systemImage: "square.and.pencil")
                    }
                } footer: {
                    Text("Search results and covers come from Open Library. Only what you type in the search box is sent to them.")
                }
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationTitle("Add a Book")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task(id: query) { await runSearch() }
            .onAppear { status = shelf; focused = true }
        }
        #if os(macOS)
        .frame(width: 480, height: 560)
        #endif
    }

    private func runSearch() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 3 else { results = []; failed = false; return }
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        searching = true; failed = false
        do {
            let r = try await OpenLibrary.search(q)
            if !Task.isCancelled { results = r }
        } catch {
            if !Task.isCancelled { failed = true; results = [] }
        }
        searching = false
    }

    private func add(title: String, author: String, pages: Int, coverURL: String?) {
        let b = Book(title: title, author: author, status: status, totalPages: pages)
        b.coverURL = coverURL
        let today = Calendar.current.startOfDay(for: .now)
        if status != .want { b.startedAt = today }
        if status == .done { b.finishedAt = today; b.currentPage = pages; b.percent = 100 }
        withMotion(Motion.snappy) { context.insert(b) }
        SoundFX.shared.play(.success)
        onAdded(b)
        dismiss()
    }
}

// MARK: - Book details

struct BookEditorSheet: View {
    @Bindable var book: Book
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @State private var pick: PhotosPickerItem?
    @State private var uploading = false
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .top, spacing: Space.l) {
                        VStack(spacing: Space.s) {
                            BookCover(book: book, width: 96)
                            PhotosPicker(selection: $pick, matching: .images) {
                                Label(uploading ? "Adding…" : (book.coverID == nil && book.coverURL == nil ? "Add Cover" : "Change"), systemImage: "photo")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.borderless)
                            if book.coverID != nil || book.coverURL != nil {
                                Button("Remove", role: .destructive) { removeCover() }.font(.caption).buttonStyle(.borderless)
                            }
                        }
                        VStack(alignment: .leading, spacing: Space.s) {
                            TextField("Title", text: $book.title, axis: .vertical).font(.title3.weight(.semibold)).fontDesign(.serif)
                            TextField("Author", text: $book.author)
                        }
                        .textFieldStyle(.plain)
                    }
                }
                Section {
                    Picker("Shelf", selection: Binding(get: { book.status }, set: { s in withMotion(Motion.snappy) { BookActions.move(book, to: s, app: app) } })) {
                        ForEach(BookStatus.allCases) { Text($0.short).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section("Progress") {
                    LabeledContent("Pages in the book") {
                        TextField("Unknown", value: $book.totalPages, format: .number).multilineTextAlignment(.trailing)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                    }
                    if book.status == .reading {
                        if book.totalPages > 0 {
                            Stepper("Current page: \(book.currentPage)", value: Binding(get: { book.currentPage }, set: { book.currentPage = min(book.totalPages, max(0, $0)) }), in: 0...max(book.totalPages, 1), step: 1)
                        } else {
                            VStack(alignment: .leading) {
                                Text("Read: \(Int(book.percent))%")
                                Slider(value: $book.percent, in: 0...100, step: 1).tint(Brand.saffronDeep)
                            }
                        }
                        ProgressBar(value: book.progress)
                    }
                    if book.status != .want {
                        DatePicker("Started", selection: Binding(get: { book.startedAt ?? .now }, set: { book.startedAt = $0 }), in: ...Date.now, displayedComponents: .date)
                    }
                    if book.status == .done {
                        DatePicker("Finished", selection: Binding(get: { book.finishedAt ?? .now }, set: { book.finishedAt = $0 }), in: (book.startedAt ?? .distantPast)...Date.now, displayedComponents: .date)
                    }
                }
                if book.status == .done {
                    Section("Your rating") { Stars(value: book.rating, size: 22) { book.rating = $0 } }
                }
                Section("Notes") {
                    TextField("Thoughts, quotes, what stayed with you…", text: $book.notes, axis: .vertical).lineLimit(3...12)
                }
                Section {
                    Button("Delete Book", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Added \(book.createdAt.formatted(date: .abbreviated, time: .omitted))")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(book.title.isEmpty ? "Book" : book.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Delete “\(book.title)”?", isPresented: $confirmDelete) {
                Button("Delete", role: .destructive) { BookActions.delete(book, context: context); dismiss() }
            }
            .onChange(of: pick) { _, item in
                guard let item else { return }
                uploading = true
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let prepared = await Task.detached(operation: { MediaStore.prepare(data, maxEdge: 900) }).value {
                        let id = UUID().uuidString.lowercased()
                        MediaStore.shared.save(prepared.data, id: id)
                        if let old = book.coverID { MediaStore.shared.trashCloud(book.coverPath); MediaStore.shared.removeLocal(old) }
                        book.coverID = id
                        book.coverPath = nil
                        SoundFX.shared.play(.tap)
                    }
                    uploading = false
                    pick = nil
                }
            }
        }
        #if os(macOS)
        .frame(width: 500, height: 640)
        #endif
    }

    private func removeCover() {
        if let id = book.coverID {
            MediaStore.shared.trashCloud(book.coverPath)
            MediaStore.shared.removeLocal(id)
            book.coverID = nil
            book.coverPath = nil
        } else {
            book.coverURL = nil
        }
    }
}
