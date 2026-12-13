import SwiftUI
import AVFoundation
import PhotosUI

// MARK: - B-roll bin

/// The B-roll bin on the Performance page: clips that aren't the performance, which Auto edit
/// cuts in anywhere for variety. Add from the gallery, take one out with its x.
struct BrollSheet: View {
    let model: EditorModel
    @State private var picking = false
    @State private var items: [PhotosPickerItem] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text("B-roll")
                    .font(.title3.weight(.bold))
                Text("Clips that aren't the performance: the crowd, the street, your hands on the keys. Where they were shot doesn't matter. Auto edit cuts them in where your edit needs variety, or as much as you ask for (type \u{201C}more b-roll\u{201D}).")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)

                if model.brollClips.isEmpty {
                    Text("No B-roll yet.")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.vertical, 8)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                        ForEach(model.brollClips) { clip in
                            tile(clip)
                        }
                    }
                }

                Button {
                    picking = true
                } label: {
                    Label("Add from your gallery", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassButtonStyle(tint: Tint.teal, selected: true, big: true))
                .disabled(!model.canAddBroll)

                Text(model.brollClips.count >= EditorModel.maxBroll
                     ? "\(EditorModel.maxBroll) clips is the most."
                     : "Nothing goes on your timeline until you run Auto edit, Shuffle or Remix. Taking a clip out takes it off your cuts too.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
            }
            .padding(20)
        }
        .photosPicker(isPresented: $picking, selection: $items,
                      maxSelectionCount: max(1, EditorModel.maxBroll - model.brollClips.count),
                      matching: .any(of: [.videos, .images]), preferredItemEncoding: .current,
                      photoLibrary: .shared())
        .onChange(of: items) { _, chosen in
            guard !chosen.isEmpty else { return }
            items = []
            Task { await model.addBroll(chosen) }
        }
    }

    private func tile(_ clip: SavedOverlay) -> some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if let thumb = model.brollMedia[clip.id]?.thumbnail {
                    Image(uiImage: thumb)
                        .resizable()
                        .scaledToFill()
                } else {
                    Tint.surface2
                }
            }
            .frame(width: 84, height: 120)
            .clipped()
            .overlay(alignment: .bottomLeading) {
                Image(systemName: clip.isVideo ? "video" : "photo")
                    .font(.caption2)
                    .padding(4)
                    .background(.black.opacity(0.6))
            }
            Button {
                model.removeBroll(clip.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(.black.opacity(0.7))
            }
            .accessibilityLabel("Take this out of B-roll")
        }
        .frame(width: 84, height: 120)
    }
}

// MARK: - Rate clips

/// Rate clips: each take plays in turn. Swipe right (a heart) and Auto edit uses it more, left
/// (an X) and it uses it less. Nothing is ever left out. Skip leaves it as it was.
struct RateClipsView: View {
    let model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var drag: CGFloat = 0
    /// The heart or X that pops up when a swipe counts (1 heart, -1 X, 0 none).
    @State private var popped = 0
    /// A swipe is sliding off: no other rating until the next take is up.
    @State private var moving = false
    @State private var player = AVQueuePlayer()
    @State private var looper: AVPlayerLooper?
    @State private var armed = 0
    private let bump = UIImpactFeedbackGenerator(style: .medium)
    private let tick = UISelectionFeedbackGenerator()

    /// How far a swipe has to go to count.
    private let reach: CGFloat = 110

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Done rating")
                Spacer()
                VStack(spacing: 2) {
                    Text("Rate clips")
                        .font(.headline)
                    if model.layers.indices.contains(index) {
                        Text("Take \(index + 1) of \(model.layers.count)\(ratedWords)")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }

            ZStack {
                PlayerView(player: player)
                    .background(Color.black)
                    .overlay(alignment: .leading) { mark(-1) }
                    .overlay(alignment: .trailing) { mark(1) }
                    .offset(x: drag)
                    .rotationEffect(.degrees(Double(drag / 40)))
                    .gesture(swipe)
                if popped != 0 {
                    Image(systemName: popped > 0 ? "heart.fill" : "xmark")
                        .font(.system(size: 110, weight: .bold))
                        .foregroundStyle(popped > 0 ? Tint.bad : .white)
                        .shadow(radius: 12)
                        .allowsHitTesting(false)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            HStack(spacing: 6) {
                Image(systemName: "arrow.left")
                Text("Use less")
                Spacer()
                Text("Use more")
                Image(systemName: "arrow.right")
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white.opacity(0.7))
            .padding(.horizontal, 8)

            HStack(spacing: 12) {
                rateButton(icon: "xmark", text: "Less", rating: -1)
                Button { if !moving { advance() } } label: {
                    Text("Skip").frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassButtonStyle(tint: Tint.calm))
                rateButton(icon: "heart.fill", text: "More", rating: 1)
            }
            Text("Auto edit, Shuffle and Remix use your ratings. Less still gets used, just not as often.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
        }
        .padding(16)
        .background(Tint.backdrop.ignoresSafeArea())
        .foregroundStyle(.white)
        .onAppear {
            bump.prepare()
            tick.prepare()
            play()
        }
        .onDisappear {
            player.pause()
            looper = nil
        }
    }

    private var ratedWords: String {
        guard model.layers.indices.contains(index) else { return "" }
        switch model.layers[index].rating {
        case 1: return " · liked"
        case -1: return " · used less"
        default: return ""
        }
    }

    /// The heart or X at the edge, growing in as the swipe goes its way.
    private func mark(_ side: Int) -> some View {
        let progress = min(1, max(0, CGFloat(side) * drag / reach))
        return Image(systemName: side > 0 ? "heart.fill" : "xmark")
            .font(.system(size: 54, weight: .bold))
            .foregroundStyle(side > 0 ? Tint.bad : .white)
            .shadow(radius: 8)
            .scaleEffect(0.5 + 0.7 * progress)
            .opacity(Double(progress))
            .padding(24)
            .allowsHitTesting(false)
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                guard !moving else { return }
                drag = value.translation.width
                // A tick when the swipe goes far enough to count (and back).
                let now = drag > reach ? 1 : (drag < -reach ? -1 : 0)
                if now != armed {
                    armed = now
                    tick.selectionChanged()
                }
            }
            .onEnded { value in
                let moved = value.translation.width
                armed = 0
                if moved > reach {
                    rate(1)
                } else if moved < -reach {
                    rate(-1)
                } else if !moving {
                    withAnimation(.spring(duration: 0.3)) { drag = 0 }
                }
            }
    }

    private func rateButton(icon: String, text: String, rating: Int) -> some View {
        Button { rate(rating) } label: {
            Label(text, systemImage: icon).frame(maxWidth: .infinity)
        }
        .buttonStyle(GlassButtonStyle(tint: rating > 0 ? Tint.bad : Tint.calm,
                                      selected: model.layers.indices.contains(index) && model.layers[index].rating == rating))
    }

    /// Counts the rating: the heart or X pops, the phone taps, the take slides off, the next comes.
    private func rate(_ rating: Int) {
        guard model.layers.indices.contains(index), !moving else { return }
        moving = true
        model.rateTake(index, rating)
        bump.impactOccurred(intensity: rating > 0 ? 1 : 0.6)
        withAnimation(.spring(duration: 0.35, bounce: 0.5)) { popped = rating }
        withAnimation(.easeIn(duration: 0.25)) { drag = CGFloat(rating) * 600 }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(.easeOut(duration: 0.15)) { popped = 0 }
            moving = false
            advance()
        }
    }

    private func advance() {
        drag = 0
        if index + 1 < model.layers.count {
            index += 1
            play()
        } else {
            model.notice = "Rated. Auto edit, Shuffle and Remix now use your ratings."
            dismiss()
        }
    }

    /// Loops the kept part of the take on screen, with its own sound.
    private func play() {
        guard model.layers.indices.contains(index) else { return }
        let layer = model.layers[index]
        player.pause()
        looper = nil
        player.removeAllItems()
        let item = AVPlayerItem(asset: layer.asset)
        let start = layer.trackStart + layer.trimStart
        let length = max(0.5, layer.length - layer.trimStart - layer.trimEnd)
        let range = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                duration: CMTime(seconds: length, preferredTimescale: 600))
        looper = AVPlayerLooper(player: player, templateItem: item, timeRange: range)
        player.play()
    }
}

/// Tap a B-roll slice on the timeline: full screen, with its clip's frames in a strip under a
/// fixed window as long as the slice. Drag the strip to pick which part of the footage shows.
struct BrollSliceEditor: View {
    let model: EditorModel
    let pieceID: UUID
    @Environment(\.dismiss) private var dismiss
    /// Seconds into the clip where the slice starts.
    @State private var trim: Double = 0
    @State private var dragFrom: Double?
    @State private var frames: [UIImage] = []
    @State private var player = AVQueuePlayer()
    @State private var looper: AVPlayerLooper?
    private let tick = UISelectionFeedbackGenerator()

    private let stripHeight: CGFloat = 96
    /// A frame tile's width in the strip (a 9:16 frame at the strip's height).
    private let tileWidth: CGFloat = 54

    var body: some View {
        let piece = model.overlay(pieceID)
        let footage = model.brollFootage(pieceID)
        VStack(spacing: 14) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Cancel")
                Spacer()
                Text("B-roll")
                    .font(.headline)
                Spacer()
                Button {
                    model.setBrollTrim(pieceID, to: trim)
                    dismiss()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Tint.accent)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Done")
            }

            PlayerView(player: player)
                .background(Color.black)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let piece, let footage {
                strip(length: piece.length, clip: footage.length)
                Text("\(LaneMetrics.short(trim)) to \(LaneMetrics.short(trim + piece.length)) of \(LaneMetrics.short(footage.length))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
                Text("Drag the strip to pick which part of the clip shows.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
            } else {
                Text("This B-roll isn't on the timeline anymore.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(16)
        .background(Tint.backdrop.ignoresSafeArea())
        .foregroundStyle(.white)
        .onAppear {
            trim = piece?.trimStart ?? 0
            tick.prepare()
            player.isMuted = true
            play()
        }
        .task { await loadFrames() }
        .onDisappear {
            player.pause()
            looper = nil
        }
    }

    /// Points per second in the strip: the slice's window is about 160 wide, and the whole strip
    /// stays a sensible length for a long clip.
    private func scale(length: Double, clip: Double) -> CGFloat {
        let fit = 160 / max(length, 0.1)
        let longest = 4000 / max(clip, 0.1)
        return CGFloat(min(fit, longest))
    }

    private func frameCount(length: Double, clip: Double) -> Int {
        let wide = CGFloat(clip) * scale(length: length, clip: clip)
        return min(60, max(4, Int((wide / tileWidth).rounded(.up))))
    }

    /// The clip's frames sliding under a fixed window in the middle; outside it is dimmed.
    private func strip(length: Double, clip: Double) -> some View {
        let pps = scale(length: length, clip: clip)
        let windowWidth = max(24, CGFloat(length) * pps)
        let stripWidth = CGFloat(clip) * pps
        let count = frameCount(length: length, clip: clip)
        let tile = stripWidth / CGFloat(count)
        let latest = max(0, clip - length - 0.05)
        return GeometryReader { geo in
            let middle = geo.size.width / 2
            let windowLeft = middle - windowWidth / 2
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { index in
                        Group {
                            if index < frames.count {
                                Image(uiImage: frames[index])
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Tint.surface2
                            }
                        }
                        .frame(width: tile, height: stripHeight)
                        .clipped()
                    }
                }
                .frame(width: stripWidth, height: stripHeight, alignment: .leading)
                .offset(x: windowLeft - CGFloat(trim) * pps)

                Color.black.opacity(0.6)
                    .frame(width: max(0, windowLeft), height: stripHeight)
                Color.black.opacity(0.6)
                    .frame(width: max(0, windowLeft), height: stripHeight)
                    .offset(x: windowLeft + windowWidth)
                Rectangle()
                    .stroke(Tint.accent, lineWidth: 3)
                    .frame(width: windowWidth, height: stripHeight)
                    .offset(x: windowLeft)
            }
            .frame(width: geo.size.width, height: stripHeight, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if dragFrom == nil {
                        dragFrom = trim
                        stopLoop()
                    }
                    let start = dragFrom ?? trim
                    var next = start - Double(drag.translation.width / pps)
                    next = min(max(0, next), latest)
                    if Int(next * 4) != Int(trim * 4) { tick.selectionChanged() }
                    trim = next
                    show(next)
                }
                .onEnded { _ in
                    dragFrom = nil
                    play()
                })
        }
        .frame(height: stripHeight)
        .accessibilityElement()
        .accessibilityLabel("Which part of the clip shows")
        .accessibilityValue("From \(LaneMetrics.short(trim))")
        .accessibilityAdjustableAction { direction in
            let step = 0.5
            let next = direction == .increment ? trim + step : trim - step
            trim = min(max(0, next), latest)
            play()
        }
    }

    /// Plays the picked part over and over, without sound.
    private func play() {
        guard let footage = model.brollFootage(pieceID), let piece = model.overlay(pieceID) else { return }
        stopLoop()
        let item = AVPlayerItem(asset: footage.asset)
        let range = CMTimeRange(start: CMTime(seconds: footage.trackStart + trim, preferredTimescale: 600),
                                duration: CMTime(seconds: max(0.2, piece.length), preferredTimescale: 600))
        looper = AVPlayerLooper(player: player, templateItem: item, timeRange: range)
        player.play()
    }

    private func stopLoop() {
        player.pause()
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
    }

    /// While dragging: the frame where the slice would start.
    private func show(_ seconds: Double) {
        guard let footage = model.brollFootage(pieceID) else { return }
        if player.currentItem == nil {
            player.insert(AVPlayerItem(asset: footage.asset), after: nil)
        }
        let tolerance = CMTime(seconds: 0.05, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: footage.trackStart + seconds, preferredTimescale: 600),
                    toleranceBefore: tolerance, toleranceAfter: tolerance)
    }

    /// The strip's frames, one after another so they fill in as they come.
    private func loadFrames() async {
        guard let footage = model.brollFootage(pieceID), let piece = model.overlay(pieceID) else { return }
        let count = frameCount(length: piece.length, clip: footage.length)
        let generator = AVAssetImageGenerator(asset: footage.asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 160)
        let slack = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = slack
        generator.requestedTimeToleranceAfter = slack
        var made: [UIImage] = []
        for index in 0..<count {
            if Task.isCancelled { return }
            let seconds = footage.trackStart + footage.length * (Double(index) + 0.5) / Double(count)
            let at = CMTime(seconds: seconds, preferredTimescale: 600)
            if let image = (try? await generator.image(at: at)).map({ UIImage(cgImage: $0.image) }) {
                made.append(image)
            } else if let last = made.last {
                made.append(last)
            } else {
                continue
            }
            frames = made
        }
    }
}
