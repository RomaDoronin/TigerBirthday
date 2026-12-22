import ImageIO
import SwiftUI

struct GIFView: UIViewRepresentable {
    let url: URL
    let animate: Bool

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        let coordinator = context.coordinator
        guard coordinator.url != url || coordinator.animate != animate else { return }

        coordinator.url = url
        coordinator.animate = animate
        let playbackID = UUID()
        coordinator.playbackID = playbackID

        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            view.image = UIImage(cgImage: image)
        }

        guard animate else { return }
        CGAnimateImageAtURLWithBlock(url as CFURL, nil) { [weak view, weak coordinator] _, frame, stop in
            guard let view, coordinator?.playbackID == playbackID else {
                stop.pointee = true
                return
            }
            view.image = UIImage(cgImage: frame)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    static func dismantleUIView(_ view: UIImageView, coordinator: Coordinator) {
        coordinator.playbackID = nil
    }

    final class Coordinator {
        var url: URL?
        var animate = false
        var playbackID: UUID?
    }
}
