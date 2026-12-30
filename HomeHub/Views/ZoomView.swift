import SwiftUI

/// Een beeld dat je groter maakt door te knijpen of twee keer te tikken, en daarna kunt verschuiven.
struct ZoomView: UIViewRepresentable {
    let image: UIImage
    var background = UIColor.clear
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> ZoomScroll {
        let view = ZoomScroll()
        view.delegate = context.coordinator
        view.backgroundColor = background
        view.picture.image = image
        let twice = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.twice(_:)))
        twice.numberOfTapsRequired = 2
        view.addGestureRecognizer(twice)
        return view
    }
    func updateUIView(_ view: ZoomScroll, context: Context) { if view.picture.image !== image { view.picture.image = image; view.zoomScale = 1; view.setNeedsLayout() } }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        func viewForZooming(in view: UIScrollView) -> UIView? { (view as? ZoomScroll)?.picture }
        func scrollViewDidZoom(_ view: UIScrollView) { (view as? ZoomScroll)?.center() }
        @objc func twice(_ tap: UITapGestureRecognizer) {
            guard let view = tap.view as? ZoomScroll else { return }
            if view.zoomScale > 1.05 { view.setZoomScale(1, animated: true); return }
            let point = tap.location(in: view.picture), size = CGSize(width: view.bounds.width / 3, height: view.bounds.height / 3)
            view.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}

final class ZoomScroll: UIScrollView {
    let picture = UIImageView()
    private var lastSize = CGSize.zero
    override init(frame: CGRect) {
        super.init(frame: frame)
        maximumZoomScale = 6
        showsHorizontalScrollIndicator = false; showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        picture.contentMode = .scaleAspectFit
        addSubview(picture)
        isAccessibilityElement = true
        accessibilityLabel = "Foto"
        accessibilityHint = "Tik twee keer om in te zoomen"
    }
    required init?(coder: NSCoder) { nil }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastSize || zoomScale == 1, let size = picture.image?.size, size.width > 0, size.height > 0, bounds.width > 0 else { return }
        if bounds.size != lastSize { lastSize = bounds.size; zoomScale = 1 }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        if zoomScale == 1, picture.frame.size != fitted { picture.frame = CGRect(origin: .zero, size: fitted); contentSize = fitted }
        center()
    }
    func center() {
        let x = max((bounds.width - picture.frame.width) / 2, 0), y = max((bounds.height - picture.frame.height) / 2, 0)
        let inset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        if contentInset != inset { contentInset = inset }
    }
}
