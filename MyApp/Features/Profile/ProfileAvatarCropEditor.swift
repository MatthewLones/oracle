import SwiftUI
import UIKit

struct ProfileAvatarCropEditor: View {
    let image: UIImage
    var save: (UIImage) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var controller = ProfileAvatarCropController()
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        GeometryReader { geometry in
            let side = max(80, min(geometry.size.width - 32, geometry.size.height - 180))
            VStack(spacing: 20) {
                HStack {
                    Button("Cancel") { dismiss() }.frame(minHeight: 44).contentShape(Rectangle())
                        .accessibilityIdentifier("profile.photo.crop.cancel")
                    Spacer()
                    Text("Edit photo").font(.system(size: 17, weight: .semibold))
                    Spacer()
                    Button("Use Photo") {
                        guard !saving, let image = controller.croppedImage() else { return }
                        saving = true
                        do { try save(image) }
                        catch { self.error = error.localizedDescription; saving = false }
                    }.frame(minHeight: 44).contentShape(Rectangle()).fontWeight(.semibold)
                        .disabled(saving).accessibilityIdentifier("profile.photo.crop.save")
                }.font(.system(size: 16)).padding(.horizontal, 20).padding(.top, 12)
                Spacer(minLength: 0)
                ProfileAvatarCropViewport(image: image, controller: controller)
                    .frame(width: side, height: side)
                    .overlay {
                        ProfileAvatarCropMask().fill(.black.opacity(0.5), style: FillStyle(eoFill: true)).allowsHitTesting(false)
                        Circle().stroke(.white.opacity(0.9), lineWidth: 1.5).allowsHitTesting(false)
                    }
                    .accessibilityIdentifier("profile.photo.crop.viewport")
                Spacer(minLength: 0)
                HStack(spacing: 40) {
                    Button { controller.rotate() } label: {
                        Image(systemName: "rotate.left").font(.system(size: 23)).frame(width: 50, height: 50)
                    }.accessibilityLabel("Rotate photo").accessibilityIdentifier("profile.photo.crop.rotate")
                    Button("Reset") { controller.reset() }.accessibilityIdentifier("profile.photo.crop.reset")
                }.buttonStyle(.plain).padding(.bottom, 20)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.background(.black).foregroundStyle(.white).interactiveDismissDisabled(saving)
            .alert("Couldn't save photo", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
    }
}

private struct ProfileAvatarCropMask: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path(rect); path.addEllipse(in: rect); return path
    }
}

@MainActor final class ProfileAvatarCropController {
    weak var surface: ProfileAvatarCropViewport.Surface?
    func croppedImage() -> UIImage? { surface?.croppedImage() }
    func rotate() { surface?.rotate() }
    func reset() { surface?.resetCrop() }
}

struct ProfileAvatarCropViewport: UIViewRepresentable {
    let image: UIImage
    let controller: ProfileAvatarCropController
    func makeUIView(context: Context) -> Surface {
        let view = Surface(); view.setImage(image); controller.surface = view; return view
    }
    func updateUIView(_ view: Surface, context: Context) { controller.surface = view; view.setImage(image) }
    final class Surface: UIView, UIScrollViewDelegate {
        let scroll = UIScrollView()
        let photo = UIImageView()
        private var original: UIImage?
        private var image: UIImage?
        private var needsCropReset = true
        private var lastSize = CGSize.zero
        override init(frame: CGRect) {
            super.init(frame: frame)
            clipsToBounds = true; backgroundColor = .black
            scroll.delegate = self; scroll.contentInsetAdjustmentBehavior = .never
            scroll.showsVerticalScrollIndicator = false; scroll.showsHorizontalScrollIndicator = false
            scroll.bouncesZoom = true; scroll.decelerationRate = .fast
            scroll.addSubview(photo); addSubview(scroll)
            scroll.accessibilityIdentifier = "profile.photo.crop.scroll"
            scroll.accessibilityLabel = "Photo crop. Pinch to zoom and drag to reposition."
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        func setImage(_ image: UIImage) {
            guard original !== image else { return }
            original = image; self.image = ProfileAvatarImage.normalized(image)
            needsCropReset = true; setNeedsLayout()
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            scroll.frame = bounds
            if needsCropReset || lastSize != bounds.size { configureCrop() }
        }
        private func configureCrop() {
            guard let image, bounds.width > 0, bounds.height > 0 else { return }
            needsCropReset = false; lastSize = bounds.size
            scroll.minimumZoomScale = 0.0001; scroll.maximumZoomScale = 100
            scroll.setZoomScale(1, animated: false)
            photo.image = image; photo.frame = CGRect(origin: .zero, size: image.size)
            scroll.contentSize = image.size
            let minimum = max(bounds.width / image.size.width, bounds.height / image.size.height)
            scroll.minimumZoomScale = minimum; scroll.maximumZoomScale = minimum * 6
            scroll.setZoomScale(minimum, animated: false)
            scroll.contentOffset = CGPoint(x: max(0, (image.size.width * minimum - bounds.width) / 2),
                                           y: max(0, (image.size.height * minimum - bounds.height) / 2))
        }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { photo }
        func croppedImage() -> UIImage? {
            guard let image else { return nil }
            let scale = max(0.0001, scroll.zoomScale)
            return ProfileAvatarImage.crop(image, visibleRect: CGRect(
                x: scroll.contentOffset.x / scale, y: scroll.contentOffset.y / scale,
                width: scroll.bounds.width / scale, height: scroll.bounds.height / scale))
        }
        func rotate() {
            guard let image else { return }
            self.image = ProfileAvatarImage.quarterTurn(image); needsCropReset = true; setNeedsLayout()
        }
        func resetCrop() {
            guard let original else { return }
            image = ProfileAvatarImage.normalized(original); needsCropReset = true; setNeedsLayout()
        }
    }
}
