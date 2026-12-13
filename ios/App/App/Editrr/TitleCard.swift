import SwiftUI
import PhotosUI

// MARK: - Title cards

/// What's behind a title card's words: one of the gradients, one of the flat colors, or a still
/// (your photo, or the frame at the playhead, for a freeze frame).
enum CardBackground: Equatable {
    case gradient(Int)
    case color(Int)
    case still
}

/// The title card looks to pick from.
enum CardLook {
    static let gradients: [[Color]] = [
        [hex(0xFF5F6D), hex(0xFFC371)],              // sunset
        [hex(0xF12711), hex(0xF5AF19)],              // fire
        [hex(0xF953C6), hex(0xB91D73)],              // candy
        [hex(0xED4264), hex(0xFFEDBC)],              // peach
        [hex(0x8E2DE2), hex(0x4A00E0)],              // grape
        [hex(0x2C3E50), hex(0xFD746C)],              // dusk
        [hex(0x2193B0), hex(0x6DD5ED)],              // ocean
        [hex(0x00C9FF), hex(0x92FE9D)],              // aurora
        [hex(0x00B09B), hex(0x96C93D)],              // mint
        [hex(0x0F2027), hex(0x203A43), hex(0x2C5364)], // night
        [hex(0x141E30), hex(0x243B55)],              // royal
        [hex(0x000000), hex(0x434343)],              // charcoal
    ]

    static let colors: [Color] = [
        hex(0x000000), hex(0xFFFFFF), hex(0xF5EBDD), hex(0xFCBF49),
        hex(0xF77F00), hex(0xE63946), hex(0xFF70A6), hex(0x7B2CBF),
        hex(0x1D3557), hex(0x2A9D8F), hex(0x48CAE4), hex(0x6C757D),
    ]
    /// Flat colors light enough to need dark words (white, cream, yellow, sky).
    static let light: Set<Int> = [1, 2, 3, 10]

    private static func hex(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 0xFF) / 255,
              green: Double((value >> 8) & 0xFF) / 255,
              blue: Double(value & 0xFF) / 255)
    }
}

/// The card itself, at any size: the background, filling the frame, and the words in the middle.
/// The sheet shows it small; the same view is drawn full size for the video.
struct CardFace: View {
    let background: CardBackground
    let words: String
    let still: UIImage?
    let size: CGSize

    var body: some View {
        let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        let dark = darkWords
        ZStack {
            backdrop
            if !trimmed.isEmpty {
                Text(trimmed)
                    .font(.system(size: min(size.width, size.height) * 0.09, weight: .heavy))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(dark ? Color.black : Color.white)
                    .shadow(color: .black.opacity(dark ? 0 : 0.35), radius: size.width * 0.01)
                    .padding(.horizontal, size.width * 0.08)
                    .minimumScaleFactor(0.4)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    @ViewBuilder private var backdrop: some View {
        switch background {
        case .gradient(let index):
            let colors = CardLook.gradients.indices.contains(index) ? CardLook.gradients[index] : [Color.black]
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        case .color(let index):
            CardLook.colors.indices.contains(index) ? CardLook.colors[index] : Color.black
        case .still:
            if let still {
                Image(uiImage: still)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else {
                Color.black
            }
        }
    }

    private var darkWords: Bool {
        if case .color(let index) = background { return CardLook.light.contains(index) }
        return false
    }

    /// The card drawn full size (1080 x 1920, or 1920 x 1080 for a horizontal video), as a PNG.
    @MainActor
    static func render(background: CardBackground, words: String, still: UIImage?, wide: Bool) -> Data? {
        let size = wide ? CGSize(width: 1920, height: 1080) : CGSize(width: 1080, height: 1920)
        let renderer = ImageRenderer(content: CardFace(background: background, words: words, still: still, size: size))
        renderer.scale = 1
        return renderer.uiImage?.pngData()
    }
}

/// The + at the end of the video track, Title card: pick a gradient, a flat color, your own photo
/// or the frame at the playhead (a freeze frame), type the words if you want some, and how long
/// it shows. It goes on the track after everything.
struct TitleCardSheet: View {
    let model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var background: CardBackground = .gradient(0)
    @State private var words = ""
    @State private var length: Double = 3
    @State private var still: UIImage?
    @State private var photoItem: PhotosPickerItem?
    @State private var picking = false
    @State private var adding = false
    @State private var problem: String?

    private let lengths: [Double] = [2, 3, 5]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 6)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Cancel")
                Spacer()
                Text("Title card").font(.headline)
                Spacer()
                Button { add() } label: {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Tint.accent)
                        .frame(width: 44, height: 44)
                }
                .disabled(adding || (background == .still && still == nil))
                .accessibilityLabel("Add the title card")
            }
            .padding(.horizontal, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    preview
                        .frame(maxWidth: .infinity)

                    TextField("Words (optional)", text: $words, axis: .vertical)
                        .lineLimit(1...3)
                        .padding(12)
                        .background(Tint.surface2)

                    heading("Gradients")
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(CardLook.gradients.indices, id: \.self) { index in
                            swatch(.gradient(index)) {
                                LinearGradient(colors: CardLook.gradients[index],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
                            }
                        }
                    }

                    heading("Colors")
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(CardLook.colors.indices, id: \.self) { index in
                            swatch(.color(index)) { CardLook.colors[index] }
                        }
                    }

                    heading("Photo")
                    HStack(spacing: 8) {
                        stillButton(icon: "photo", text: "Your photo") { picking = true }
                        stillButton(icon: "pause.rectangle", text: "Freeze this frame") {
                            Task { await freeze() }
                        }
                    }

                    heading("Length")
                    HStack(spacing: 8) {
                        ForEach(lengths, id: \.self) { seconds in
                            Button { length = seconds } label: {
                                Text("\(Int(seconds)) sec")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .foregroundStyle(length == seconds ? Tint.ink : Color.white)
                                    .background(length == seconds ? Tint.accent : Tint.surface2)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let problem {
                        Text(problem)
                            .font(.footnote)
                            .foregroundStyle(Tint.bad)
                    }
                }
                .padding(16)
            }
        }
        .padding(.top, 8)
        .background(Tint.backdrop.ignoresSafeArea())
        .foregroundStyle(.white)
        .photosPicker(isPresented: $picking, selection: $photoItem, matching: .images,
                      preferredItemEncoding: .current, photoLibrary: .shared())
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    still = image
                    background = .still
                    lastStill = "Your photo"
                    problem = nil
                } else {
                    problem = "That photo couldn't be opened. Try another one."
                }
            }
        }
    }

    /// The card as it will look, small.
    private var preview: some View {
        let height: CGFloat = model.wide ? 160 : 300
        let width = model.wide ? height * 16 / 9 : height * 9 / 16
        return CardFace(background: background, words: words, still: still, size: CGSize(width: width, height: height))
            .overlay { Rectangle().stroke(.white.opacity(0.25), lineWidth: 1) }
            .accessibilityLabel("Title card preview")
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white.opacity(0.7))
    }

    /// A square to pick a background, outlined in the accent when it's the one.
    private func swatch<Fill: View>(_ choice: CardBackground, @ViewBuilder fill: () -> Fill) -> some View {
        let picked = background == choice
        return Button { background = choice } label: {
            fill()
                .aspectRatio(1, contentMode: .fit)
                .overlay { Rectangle().stroke(picked ? Tint.accent : .white.opacity(0.2), lineWidth: picked ? 3 : 1) }
        }
        .buttonStyle(.plain)
    }

    private func stillButton(icon: String, text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 19, weight: .semibold))
                Text(text).font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(Tint.surface2)
            .overlay {
                if background == .still, still != nil, text == lastStill {
                    Rectangle().stroke(Tint.accent, lineWidth: 3)
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// Which still button made the picture showing (outlined).
    @State private var lastStill = ""

    private func freeze() async {
        if let frame = await model.frameAtPlayhead() {
            still = frame
            background = .still
            lastStill = "Freeze this frame"
            problem = nil
        } else {
            problem = "Move the playhead onto the performance, then try Freeze this frame again."
        }
    }

    private func add() {
        guard !adding else { return }
        adding = true
        guard let png = CardFace.render(background: background, words: words, still: still, wide: model.wide) else {
            problem = "The title card couldn't be made. Try again."
            adding = false
            return
        }
        model.addTitleCard(png, length: length)
        dismiss()
    }
}
