// PureLenz - An iOS camera app with AI-powered exposure control
// Copyright (C) 2025 nainajnahO
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.

import SwiftUI
import AVFoundation

/// The outline that rides on a tracked subject: a thin light ring, sized to
/// the subject's box. Quiet on purpose — it sits on a face for as long as the
/// subject is held, so it has to be something the eye can look past. White
/// while only the lens follows the subject; the shutter dial's yellow once
/// the light meter does too.
private struct TrackingMarker: View {
    let isFollowMetering: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder((isFollowMetering ? Color.yellow : Color.white).opacity(0.85), lineWidth: 1.5)
            // Legible over a bright subject, without a dark outline that
            // would read as a drawn box.
            .shadow(color: .black.opacity(0.35), radius: 2)
    }
}

/// The water's refracted copy of the viewfinder, up only while the water moves.
///
/// SwiftUI cannot bend the preview layer itself, so while this is up the app is
/// drawing the camera and distorting what it draws (see `WaterRefraction`).
/// Laid out exactly like the RAW snapshot in `CameraFeedView`, which is already
/// proven to match the live preview's aspect-fill framing. The live preview is
/// left running underneath: the copy is opaque, and where the warp samples past
/// its edge, live pixels show through instead of black.
///
/// Its own view so that the ~30 frames a second re-render only this, not the
/// whole camera screen.
private struct RippleCopy: View {
    let cameraVM: CameraViewModel
    let size: CGSize

    var body: some View {
        if let frame = cameraVM.focusRippleFrame {
            Image(uiImage: frame)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
                .waterRefraction(surface: cameraVM.water)
                // The copy sits over the viewfinder while the water settles; a
                // finger arriving in that tail must still reach the preview
                // underneath.
                .allowsHitTesting(false)
        }
    }
}

struct CameraFeedView: View {
    let cameraService: CameraService
    let cameraVM: CameraViewModel

    /// The preview layer, for mapping the tracked subject's sensor-space box
    /// onto the screen. Set once the preview is made (see `CameraPreview`).
    @State private var previewLayer: AVCaptureVideoPreviewLayer?

    var body: some View {
        if cameraService.status == .configured {
            GeometryReader { geometry in
                ZStack {
                    CameraPreview(
                        session: cameraService.session,
                        onCropFraction: cameraVM.setPreviewCropFraction,
                        onFocusTouch: cameraVM.focusTouch,
                        onPreviewLayer: { previewLayer = $0 }
                    )
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .opacity(cameraVM.showRAWPreview ? 0 : 1)

                    RippleCopy(cameraVM: cameraVM, size: geometry.size)

                    if cameraVM.showRAWPreview, let previewImage = cameraVM.rawPreviewImage {
                        // CameraService applies the same fixed orientation the live
                        // preview uses, so the snapshot is shown as-is — no rotation.
                        // This matches the live preview in every device orientation
                        // and works with rotation lock on.
                        Image(uiImage: previewImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                            .transition(.opacity)
                    }

                    // The tracked subject's marker. Above the water's copy on
                    // purpose: the grab lands while the finger is still down
                    // and the copy still up, and the marker is how the grab is
                    // seen. Distinct from the one-shot focus by construction —
                    // an outline that moves, rather than a lit patch that
                    // breathes where the finger lifted.
                    if let bounds = cameraService.trackedSubjectBounds, let previewLayer {
                        let rect = previewLayer.layerRectConverted(fromMetadataOutputRect: bounds)
                        TrackingMarker(isFollowMetering: cameraVM.isFollowMetering)
                            .frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX, y: rect.midY)
                            // Each new box is a real move (CameraService holds
                            // back the twitches), so a longer glide between
                            // them reads as following rather than hopping.
                            .animation(.smooth(duration: 0.35), value: rect)
                            .transition(.opacity.combined(with: .scale(scale: 1.15)))
                            .allowsHitTesting(false)
                    }
                }
                .animation(.easeOut(duration: 0.25), value: cameraService.trackedSubjectBounds == nil)
                // Fires at first layout, before any finger can land, and the
                // preview is framed to this same size, so the finger's point and
                // the water share a coordinate space by construction.
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                    cameraVM.water.resize(to: size)
                }
            }
            .ignoresSafeArea()
        } else if cameraService.status == .unauthorized {
            ContentUnavailableView(
                "Camera Access Denied",
                systemImage: "video.slash.fill",
                description: Text("Please enable camera access in Settings.")
            )
        } else if cameraService.status == .failed {
            ContentUnavailableView(
                "Camera Failed",
                systemImage: "exclamationmark.triangle.fill",
                description: Text("The camera could not be started.")
            )
        }
    }
}
