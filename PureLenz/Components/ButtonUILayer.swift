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
import TipKit

struct ButtonUILayer: View {
    // `@Observable` references — SwiftUI tracks the properties we read, so no
    // manual Bindings are needed. We only call methods and read state here.
    let cameraService: CameraService
    let cameraVM: CameraViewModel
    let exposureVM: ExposureControlViewModel
    let autoExposure: AutoExposureCoordinator
    let haptics: HapticManager
    let tutorial: Tutorial

    let sizes: ButtonSizes
    let positions: ButtonPositions
    let textPosition: CGPoint

    var body: some View {
        // Liquid Glass surfaces live in their own container (so they share a
        // single backdrop sample), with the interactive controls layered on top
        // via `.overlay`. The glass is `.interactive()` so the material reacts
        // to touch, and shaped as a circle to match the round controls.
        GlassEffectContainer(spacing: 0) {
            ZStack {
                // Capture button glass surface.
                Circle()
                    .fill(.clear)
                    .frame(width: sizes.captureButtonVisualSize, height: sizes.captureButtonVisualSize)
                    .glassEffect(.clear.interactive(), in: .circle)
                    .position(x: positions.captureX, y: positions.buttonY)

                // Preview / AI button (its glass and gesture are the same view).
                previewButton
                    .position(x: positions.previewX, y: positions.buttonY)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay {
            // Interactive controls render ON TOP of the glass.
            ZStack {
                CaptureButton(
                    exposureVM: exposureVM,
                    autoExposure: autoExposure,
                    haptics: haptics,
                    buttonSize: sizes.captureButtonSize,
                    dotSize: sizes.dotSize,
                    isoRingRadius: sizes.isoRingRadius,
                    shutterRingRadius: sizes.shutterRingRadius,
                    isoZoneRadius: sizes.isoZoneRadius,
                    onCapture: {
                        TutorialTip.takePhoto.markDone()
                        // The press is acknowledged at once (the haptic in
                        // `CaptureButton`); the shutter itself holds until a
                        // tapped focus scan has landed, capped so a press is
                        // never dropped. Flash and training frame go with the
                        // shutter, so both mark the frame actually captured.
                        // Preview captures are deliberately not gated: nothing
                        // is saved, and tapping again is free.
                        Task {
                            await cameraService.awaitFocusSettled(
                                timeout: CameraService.shutterFocusSettleTimeoutSeconds
                            )
                            cameraVM.triggerCaptureFlash()
                            autoExposure.recordTrainingSampleIfNeeded()
                            cameraService.capturePhoto()
                        }
                    }
                )
                .popoverTip(tutorial.tip(.takePhoto, .iso, .shutterSpeed), arrowEdge: .bottom)
                .position(x: positions.captureX, y: positions.buttonY)

                ExposureOverlay(
                    activeControl: exposureVM.activeControl,
                    currentISO: cameraService.currentISO,
                    currentShutterSpeed: cameraService.currentShutterSpeed,
                    deviceOrientation: cameraService.deviceOrientation
                )
                .position(x: textPosition.x, y: textPosition.y)
            }
        }
    }

    /// RAW preview button: tap captures a one-shot preview, long press triggers
    /// a manual AI inference. Disabled while a preview is in flight.
    private var previewButton: some View {
        let isBusy = cameraVM.isCapturingPreview || cameraVM.showRAWPreview
        // The button is drawn well under a fingertip's size, and a near miss
        // lands on the viewfinder and focuses. So it answers to a 44pt circle,
        // the same minimum as the framing indicator, that shares the glass's
        // left edge and grows away from the capture button right beside it.
        let touchMargin = (44 - sizes.previewButtonSize) / 2
        let touchInsets = EdgeInsets(top: touchMargin, leading: 0, bottom: touchMargin, trailing: touchMargin * 2)

        return Color.clear
            .frame(width: sizes.previewButtonSize, height: sizes.previewButtonSize)
            .glassEffect(.clear.interactive(), in: .circle)
            .padding(touchInsets)
            .contentShape(Circle())
            .disabled(isBusy)
            .opacity(isBusy ? 0.5 : 1.0)
            .onTapGesture {
                guard !isBusy else { return }
                if cameraVM.startPreviewCapture() {
                    TutorialTip.rawPreview.markDone()
                    haptics.impact(.light)
                    cameraService.capturePhoto(mode: .preview)
                }
            }
            // The end of a press is not the tap: it is reported for a completed
            // long press too, which would take a preview on every AI hold.
            .onLongPressGesture(minimumDuration: 0.5, pressing: { isPressing in
                guard isPressing else { return }
                // Press started — immediate feedback.
                haptics.impact(.medium)
                // Whichever way this gesture resolves, the next impact is
                // ~0.5s away; warm its generator now so it fires promptly.
                haptics.prepare(.heavy)
                haptics.prepare(.light)
            }) {
                // Long-press threshold reached — run manual AI inference.
                guard !isBusy else { return }
                haptics.impact(.heavy)
                TutorialTip.autoExposure.markDone()
                autoExposure.triggerManualInference()
            }
            .accessibilityLabel("Preview RAW Image - Long press to trigger AI exposure")
            // Back to the drawn size, so the tip still points at the glass.
            .padding(.vertical, -touchMargin)
            .padding(.trailing, -touchMargin * 2)
            .popoverTip(tutorial.tip(.autoExposure, .rawPreview), arrowEdge: .bottom)
    }
}
