#if DEBUG
import SwiftUI

/// Component-only touch coverage on Simulator. This never pretends to record a
/// movie or publish a journal entry; physical camera tests use the normal UI.
struct CaptureTouchHarness: View {
    static var requested: Bool { ProcessInfo.processInfo.arguments.contains("--capture-touch-harness") }
    @State private var recording = false
    @State private var touchActive = false
    @State private var starts = 0
    @State private var finishes = 0
    @State private var cancellations = 0
    @State private var taps = 0
    @State private var modeChanges = 0
    @State private var verticalTravel: CGFloat = 0
    @State private var zoom: CGFloat = 1
    @State private var shutterEnabled = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Button("Close touch harness") { dismiss() }.padding(.top, 20)
            Text("Component touch harness").font(.headline)
            Text("\(starts),\(finishes),\(cancellations),\(taps),\(modeChanges)")
                .accessibilityIdentifier("capture-touch-events")
            Text(Double(verticalTravel).formatted(.number.precision(.fractionLength(0))))
                .accessibilityIdentifier("capture-touch-travel")
            Text(Double(zoom).formatted(.number.precision(.fractionLength(2))))
                .accessibilityIdentifier("capture-touch-zoom")
            HarnessPreview(zoom: $zoom)
                .overlay { Text("Pinch").foregroundStyle(.white).allowsHitTesting(false) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            CaptureShutter(style: .photo, recording: recording, enabled: shutterEnabled,
                           identifier: "touch-harness-shutter", label: "Touch harness shutter",
                           tap: { taps += 1 }, holdBegan: {
                               starts += 1; recording = true
                               // Deliberately change presentation/admission during
                               // the acquired gesture; it must still end on lift.
                               shutterEnabled = false
                           }, holdEnded: { finishes += 1; recording = false; shutterEnabled = true },
                           holdMoved: { verticalTravel = $0 }, touchChanged: { touchActive = $0 },
                           holdCancelled: { cancellations += 1; recording = false; shutterEnabled = true })
                .frame(width: 112, height: 112)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(JournalStyle.background)
        .contentShape(Rectangle())
        .gesture(HorizontalPanGesture(enabled: !recording) { _, _, cancelled in
            if !cancelled { modeChanges += 1 }
        })
        .interactiveDismissDisabled(recording || touchActive)
    }
}

private struct HarnessPreview: UIViewRepresentable {
    @Binding var zoom: CGFloat
    func makeUIView(context: Context) -> CameraPreviewSurface.PreviewView {
        CameraPreviewSurface.PreviewView(revision: 0)
    }
    func updateUIView(_ view: CameraPreviewSurface.PreviewView, context: Context) {
        view.zoomBegan = { zoom }
        view.zoomChanged = { zoom = $0 }
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Pinch zoom surface"
        view.accessibilityIdentifier = "touch-harness-pinch"
    }
}
#endif
