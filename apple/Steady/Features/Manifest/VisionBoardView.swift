import SwiftUI
import SwiftData
import PhotosUI

/// Adding and removing vision-board pictures.
@MainActor
enum VisionActions {
    /// Import picked photos: downscale, store, and add to the board (optionally for one goal).
    @discardableResult
    static func add(_ items: [PhotosPickerItem], goalID: String?, context: ModelContext) async -> Int {
        var added = 0
        for item in items.prefix(20) {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            if await addData(data, goalID: goalID, context: context, offset: added) { added += 1 }
        }
        if added > 0 { SoundFX.shared.play(.success) }
        return added
    }

    static func addData(_ data: Data, goalID: String?, context: ModelContext, offset: Int = 0) async -> Bool {
        guard let prepared = await Task.detached(priority: .userInitiated, operation: { MediaStore.prepare(data) }).value else { return false }
        let img = VisionImage(goalID: goalID, width: prepared.width, height: prepared.height, sortIndex: Date().timeIntervalSince1970 + Double(offset))
        MediaStore.shared.save(prepared.data, id: img.mediaID)
        withMotion(Motion.snappy) { context.insert(img) }
        try? context.save()
        return true
    }

    static func delete(_ img: VisionImage, context: ModelContext) {
        MediaStore.shared.trashCloud(img.cloudPath)
        MediaStore.shared.removeLocal(img.mediaID)
        withMotion(Motion.snappy) { context.delete(img) }
        SoundFX.shared.play(.uncheck)
    }
}

/// Picture-adding button (PhotosPicker on iPhone, iPad and Mac).
struct AddPicturesButton: View {
    var goalID: String?
    var title = "Add Pictures"
    var prominent = false
    @Environment(\.modelContext) private var context
    @State private var picks: [PhotosPickerItem] = []
    @State private var busy = false

    var body: some View {
        PhotosPicker(selection: $picks, maxSelectionCount: 20, matching: .images, photoLibrary: .shared()) {
            Label(busy ? "Adding…" : title, systemImage: busy ? "hourglass" : "photo.badge.plus")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).frame(height: 34)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(prominent ? Palette.accent : nil)
        .disabled(busy)
        .onChange(of: picks) { _, items in
            guard !items.isEmpty else { return }
            busy = true
            Task {
                await VisionActions.add(items, goalID: goalID, context: context)
                picks = []
                busy = false
            }
        }
    }
}

/// One picture tile at its natural aspect ratio.
struct VisionTile: View {
    let image: VisionImage
    var showCaption = true
    var body: some View {
        MediaImage(id: image.mediaID, path: image.cloudPath)
            .aspectRatio(image.aspect, contentMode: .fit)
            .overlay(alignment: .bottomLeading) {
                if showCaption && !image.caption.isEmpty {
                    Text(image.caption)
                        .font(.footnote.weight(.semibold)).foregroundStyle(.white)
                        .lineLimit(2)
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                }
            }
            .clipShape(.rect(cornerRadius: Radius.l, style: .continuous))
            .contentShape(.rect(cornerRadius: Radius.l))
    }
}

/// The Manifest vision board: every picture, in a masonry layout.
struct VisionBoardView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \VisionImage.sortIndex, order: .reverse) private var images: [VisionImage]
    @Query(sort: \Manifestation.sortIndex) private var goals: [Manifestation]
    @State private var filter: String? = nil       // nil = all, "" = not tied to a goal, else goal id
    @State private var open: VisionImage?
    @State private var dropTargeted = false

    private var shown: [VisionImage] {
        guard let f = filter else { return images }
        return images.filter { f.isEmpty ? $0.goalID == nil : $0.goalID == f }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        chip("All", count: images.count, value: nil)
                        ForEach(goals.filter { g in images.contains { $0.goalID == g.uid.uuidString.lowercased() } }) { g in
                            chip(g.title, count: nil, value: g.uid.uuidString.lowercased(), tint: Color(hex: g.tintHex))
                        }
                        if images.contains(where: { $0.goalID == nil }) && images.contains(where: { $0.goalID != nil }) {
                            chip("Dreams", count: nil, value: "")
                        }
                    }
                }
                AddPicturesButton(goalID: filter.flatMap { $0.isEmpty ? nil : $0 }, prominent: true)
            }
            if images.isEmpty {
                empty
            } else {
                Masonry(items: shown, columns: columns) { img in
                    Button { open = img } label: { VisionTile(image: img) }
                        .buttonStyle(PressableStyle(scale: 0.98))
                        .contextMenu {
                            Button(role: .destructive) { VisionActions.delete(img, context: context) } label: { Label("Remove", systemImage: "trash") }
                        }
                }
                .animation(Motion.snappy, value: shown.map(\.uid))
            }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.accent, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .background(Palette.accent.opacity(0.06), in: .rect(cornerRadius: Radius.card))
                    .overlay { Label("Drop to add to your vision board", systemImage: "photo.badge.plus").font(.headline).foregroundStyle(Palette.accent) }
            }
        }
        .dropDestination(for: Data.self) { items, _ in
            let goal = filter.flatMap { $0.isEmpty ? nil : $0 }
            Task { for (i, d) in items.prefix(20).enumerated() { _ = await VisionActions.addData(d, goalID: goal, context: context, offset: i) } }
            return !items.isEmpty
        } isTargeted: { dropTargeted = $0 }
        .sheet(item: $open) { img in VisionViewer(images: shown, start: img) }
    }

    private var columns: Int {
        #if os(macOS)
        3
        #else
        2
        #endif
    }

    private func chip(_ title: String, count: Int?, value: String?, tint: Color = Palette.ink) -> some View {
        let on = filter == value
        return Button { withMotion(Motion.snappy) { filter = value } } label: {
            HStack(spacing: 4) {
                Text(title).lineLimit(1)
                if let count { Text("\(count)").monospacedDigit().opacity(0.6) }
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12).frame(height: 30)
            .foregroundStyle(on ? Palette.background : tint)
            .background(on ? Palette.ink : Palette.fill, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var empty: some View {
        VStack(spacing: Space.l) {
            ZStack {
                ForEach(0..<3) { i in
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(colors: [[Color(hex: "F2C48D"), Color(hex: "A9C86F"), Color(hex: "8FC1DD")][i],
                                                      [Color(hex: "B5652B"), Color(hex: "4A6B12"), Color(hex: "2F7FA6")][i]],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 80, height: 100)
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.background, lineWidth: 4))
                        .rotationEffect(.degrees(Double(i - 1) * 9))
                        .offset(x: CGFloat(i - 1) * 46, y: i == 1 ? -6 : 4)
                        .shadow(color: .black.opacity(0.1), radius: 8, y: 4)
                }
            }
            .frame(height: 120)
            VStack(spacing: Space.xs) {
                Text("See it before you live it").font(.title3.weight(.semibold)).fontDesign(.serif)
                Text("Add pictures of the places, people, habits and moments you’re working toward.")
                    .font(.subheadline).foregroundStyle(Palette.inkSecondary).multilineTextAlignment(.center).frame(maxWidth: 380)
            }
            AddPicturesButton(goalID: nil, title: "Add Your First Pictures", prominent: true)
            Text("Pictures stay private to your account.").font(.footnote).foregroundStyle(Palette.inkTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.xxl)
    }
}

/// A simple masonry: items go into whichever column is shortest.
struct Masonry<Content: View>: View {
    let items: [VisionImage]
    let columns: Int
    @ViewBuilder var content: (VisionImage) -> Content

    var body: some View {
        let cols = distribute()
        HStack(alignment: .top, spacing: Space.m) {
            ForEach(0..<columns, id: \.self) { c in
                LazyVStack(spacing: Space.m) {
                    ForEach(cols[c]) { content($0) }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func distribute() -> [[VisionImage]] {
        var out = Array(repeating: [VisionImage](), count: max(1, columns))
        var heights = Array(repeating: 0.0, count: max(1, columns))
        for item in items {
            let i = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            out[i].append(item)
            heights[i] += 1 / item.aspect
        }
        return out
    }
}

/// A goal's own pictures, in its detail screen.
struct GoalPicturesCard: View {
    let goal: Manifestation
    @Query(sort: \VisionImage.sortIndex, order: .reverse) private var all: [VisionImage]
    @State private var open: VisionImage?

    var body: some View {
        let gid = goal.uid.uuidString.lowercased()
        let images = all.filter { $0.goalID == gid }
        VStack(alignment: .leading, spacing: Space.m) {
            HStack {
                Label("Vision", systemImage: "sparkles").font(.headline).foregroundStyle(Color(hex: goal.tintHex))
                Spacer()
                AddPicturesButton(goalID: gid, title: images.isEmpty ? "Add Pictures" : "Add More")
            }
            if images.isEmpty {
                Text("Add pictures that show what this looks like when it’s real.").font(.footnote).foregroundStyle(Palette.inkSecondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.s) {
                        ForEach(images) { img in
                            Button { open = img } label: {
                                MediaImage(id: img.mediaID, path: img.cloudPath)
                                    .frame(width: 112, height: 112)
                                    .clipShape(.rect(cornerRadius: Radius.l, style: .continuous))
                            }
                            .buttonStyle(PressableStyle(scale: 0.96))
                        }
                    }
                }
            }
        }
        .padding(Space.l)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .sheet(item: $open) { img in VisionViewer(images: images, start: img) }
    }
}

/// The newest picture of a goal, as a banner across the top of its card.
struct GoalBanner: View {
    let goalID: String
    @Query(sort: \VisionImage.sortIndex, order: .reverse) private var all: [VisionImage]
    var body: some View {
        if let img = all.first(where: { $0.goalID == goalID }) {
            MediaImage(id: img.mediaID, path: img.cloudPath)
                .frame(height: 110)
                .frame(maxWidth: .infinity)
                .clipped()
        }
    }
}

/// Full-size picture viewer: swipe/arrow between pictures, edit the caption and goal, remove.
struct VisionViewer: View {
    let images: [VisionImage]
    @State var start: VisionImage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Manifestation.sortIndex) private var goals: [Manifestation]
    @State private var caption = ""

    private var index: Int { images.firstIndex { $0.uid == start.uid } ?? 0 }

    var body: some View {
        NavigationStack {
            VStack(spacing: Space.m) {
                MediaImage(id: start.mediaID, path: start.cloudPath)
                    .aspectRatio(start.aspect, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: Radius.l, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .gesture(DragGesture(minimumDistance: 30).onEnded { v in
                        if v.translation.width < -40 { step(1) } else if v.translation.width > 40 { step(-1) }
                    })
                TextField("Add a caption…", text: $caption)
                    .font(.title3).fontDesign(.serif)
                    .textFieldStyle(.plain)
                    .onSubmit(saveCaption)
                HStack {
                    Picker("Goal", selection: Binding(get: { start.goalID ?? "" }, set: { start.goalID = $0.isEmpty ? nil : $0 })) {
                        Text("Not tied to a goal").tag("")
                        ForEach(goals) { Text($0.title).tag($0.uid.uuidString.lowercased()) }
                    }
                    .labelsHidden()
                    Spacer()
                    if images.count > 1 {
                        Text("\(index + 1) / \(images.count)").font(.footnote).monospacedDigit().foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
            .padding(Space.l)
            .background(Palette.background)
            .navigationTitle("Vision")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { saveCaption(); dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button(role: .destructive) {
                        let gone = start
                        if images.count > 1 { step(1) } else { dismiss() }
                        VisionActions.delete(gone, context: context)
                    } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Remove picture")
                }
                if images.count > 1 {
                    ToolbarItem(placement: .primaryAction) { Button { step(-1) } label: { Image(systemName: "chevron.left") }.keyboardShortcut(.leftArrow, modifiers: []) }
                    ToolbarItem(placement: .primaryAction) { Button { step(1) } label: { Image(systemName: "chevron.right") }.keyboardShortcut(.rightArrow, modifiers: []) }
                }
            }
        }
        .onAppear { caption = start.caption }
        .onChange(of: start.uid) { _, _ in caption = start.caption }
        #if os(macOS)
        .frame(minWidth: 640, minHeight: 600)
        #endif
    }

    private func saveCaption() {
        let c = String(caption.prefix(200))
        if c != start.caption { start.caption = c }
    }

    private func step(_ d: Int) {
        guard !images.isEmpty else { return }
        saveCaption()
        let next = images[(index + d + images.count) % images.count]
        withMotion(Motion.snappy) { start = next }
    }
}
