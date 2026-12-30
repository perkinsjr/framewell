import SwiftUI
import AppKit

private actor ScrollWorker {
    private var stitch: ScrollJoiner
    init(_ image: CGImage, axis: ScrollAxis) throws { stitch = try ScrollJoiner(image, axis: axis) }
    func sample(_ source: CaptureSource) async throws -> (ScrollJoiner.Change, CGSize) {
        let image = try await source.capture()
        let result = stitch.append(image)
        return (result, stitch.size)
    }
    func finish() throws -> CGImage { try stitch.finish() }
}

@MainActor
final class ScrollSession: ObservableObject {
    @Published var message = "Scroll down slowly"
    @Published var dimensions = ""
    @Published var warning = false
    @Published var axis: ScrollAxis = .down
    @Published var advanced = false
    @Published var finishing = false
    private var panel: NSPanel?
    private var task: Task<Void, Never>?
    private var worker: ScrollWorker?
    private let source: CaptureSource
    private let seed: CGImage
    private var completion: ((Result<CGImage?, Error>) -> Void)?

    init(source: CaptureSource, seed: CGImage) { self.source = source; self.seed = seed }

    func run() async throws -> CGImage? {
        try await withCheckedThrowingContinuation { continuation in
            completion = { continuation.resume(with: $0) }
            let screen = source.screen
            let f = screen.visibleFrame
            let r = source.region.flipped(in: screen.frame.height).offsetBy(dx: screen.frame.minX, dy: screen.frame.minY)
            let width = ScrollingBar.size.width
            let origin = CGPoint(x: (r.midX - width / 2).clamped(f.minX + 8, f.maxX - width - 8),
                                 y: r.minY - 78 > f.minY ? r.minY - 70 : min(f.maxY - 70, r.maxY + 10))
            let frame = CGRect(origin: origin, size: ScrollingBar.size)
            panel = floatingPanel(view: ScrollControls(model: self), frame: frame, level: .statusBar, movable: true)
            restart()
        }
    }

    func restart() {
        task?.cancel()
        advanced = false
        warning = false
        message = axis == .down ? "Scroll down slowly" : "Scroll right slowly"
        dimensions = seed.size.pixels
        do {
            let worker = try ScrollWorker(seed, axis: axis)
            self.worker = worker
            task = Task { [weak self, source] in
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(for: .milliseconds(135))
                        let (change, size) = try await worker.sample(source)
                        guard !Task.isCancelled, let self else { return }
                        switch change {
                        case .same:
                            if self.warning {
                                self.warning = false
                                self.message = "Ready to continue"
                            }
                        case .added:
                            self.warning = false
                            self.advanced = true
                            self.message = "Keep scrolling or finish"
                            self.dimensions = size.pixels
                        case .lost:
                            self.warning = true
                            self.message = "Back up a little to match"
                        case .limit:
                            self.warning = true
                            self.message = "Size limit reached"
                            return
                        }
                    } catch {
                        if !Task.isCancelled { self?.end(.failure(error)) }
                        return
                    }
                }
            }
        } catch { end(.failure(error)) }
    }

    func finish() {
        guard !finishing, let worker else { return }
        finishing = true
        task?.cancel()
        task = Task {
            do { end(.success(try await worker.finish())) }
            catch { end(.failure(error)) }
        }
    }

    func cancel() { end(.success(nil)) }

    private func end(_ result: Result<CGImage?, Error>) {
        guard let completion else { return }
        self.completion = nil
        task?.cancel()
        task = nil
        panel?.orderOut(nil)
        panel = nil
        completion(result)
    }
}

struct ScrollControls: View {
    @ObservedObject var model: ScrollSession
    var body: some View {
        ScrollingBar(message: model.message, dimensions: model.dimensions, warning: model.warning,
                     advanced: model.advanced, finishing: model.finishing, axis: $model.axis,
                     finish: model.finish, cancel: model.cancel)
            .onChange(of: model.axis) { model.restart() }
    }
}
