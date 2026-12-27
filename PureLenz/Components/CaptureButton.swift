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

struct CaptureButton: View {
    // `@Observable` references — read directly, no Bindings required.
    let exposureVM: ExposureControlViewModel
    let autoExposure: AutoExposureCoordinator
    let haptics: HapticManager

    let sizes: ButtonSizes

    var onCapture: () -> Void

    /// Spoken ISO. Plain number rather than the HUD's monospaced readout —
    /// VoiceOver reads it aloud, so formatting for column alignment is noise.
    private var isoValueText: String {
        "\(Int(exposureVM.currentISO))"
    }

    /// Spoken shutter speed, as the fraction photographers actually say.
    ///
    /// Evaluated on every body pass, not only under VoiceOver, and the first of
    /// those passes can precede the capture session being configured — see
    /// `shutterDenominator(forSeconds:)` for why that used to be fatal.
    private var shutterValueText: String {
        guard let denominator = ExposureCalculator.shutterDenominator(
            forSeconds: exposureVM.currentShutterSeconds
        ) else {
            return "Not available"
        }
        return "1 over \(denominator) second"
    }

    /// One control's dot on its ring, with the HDR glow it wears while the AI
    /// moves it.
    private func dot(_ color: Color, ringRadius: CGFloat, angle: Angle) -> some View {
        let isAIAnimating = autoExposure.isAIAnimating

        return Circle()
            .fill(color)
            .frame(width: sizes.dotSize, height: sizes.dotSize)
            .shadow(color: color.opacity(isAIAnimating ? 0.9 : 0), radius: isAIAnimating ? 15 : 0)
            .shadow(color: color.opacity(isAIAnimating ? 0.7 : 0), radius: isAIAnimating ? 30 : 0)
            .offset(y: -ringRadius)
            .rotationEffect(angle)
            .opacity(isAIAnimating ? 1.0 : 0.8)
            .brightness(isAIAnimating ? 0.4 : 0)
            .allowsHitTesting(false)
    }

    var body: some View {
        // Control dots only. The Liquid Glass surface is a separate layer below
        // (see ButtonUILayer) so these dots render on top of the glass — the
        // orbiting dots sit at a larger radius than the glass disc, so they
        // can't be glass "content" and must be their own overlay layer.
        ZStack {
            // Shutter release, as its own element. VoiceOver exposes one value
            // per element, so the two exposure controls below cannot share an
            // element with each other or with this — hence three, not one.
            Color.clear
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Capture photo")
                .accessibilityAction {
                    haptics.impact(.medium)
                    onCapture()
                }

            // Outer dot (shutter control)
            dot(.yellow, ringRadius: sizes.shutterRingRadius, angle: exposureVM.shutterRotationAngle)
                .accessibilityElement()
                .accessibilityLabel("Shutter speed")
                .accessibilityValue(shutterValueText)
                .accessibilityAdjustableAction { direction in
                    // Slower shutter is the brighter end, and matches the
                    // clockwise direction of the drag, so increment slows.
                    switch direction {
                    case .increment: exposureVM.stepShutter(by: 1)
                    case .decrement: exposureVM.stepShutter(by: -1)
                    @unknown default: break
                    }
                }

            // Inner dot (ISO control)
            dot(.white, ringRadius: sizes.isoRingRadius, angle: exposureVM.isoRotationAngle)
                .accessibilityElement()
                .accessibilityLabel("ISO")
                .accessibilityValue(isoValueText)
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: exposureVM.stepISO(by: 1)
                    case .decrement: exposureVM.stepISO(by: -1)
                    @unknown default: break
                    }
                }
        }
        .frame(width: sizes.captureButtonSize, height: sizes.captureButtonSize)
        .contentShape(Circle())
        .onTapGesture {
            haptics.impact(.medium)
            onCapture()
        }
        .highPriorityGesture(
            DragGesture(minimumDistance: 10)
                .onChanged { value in
                    handleDragChange(value)
                }
                .onEnded { _ in
                    handleDragEnd()
                }
        )
        // A container, not an element: the shutter release and the two exposure
        // controls inside each need their own focus and their own value.
        .accessibilityElement(children: .contain)
    }

    private func handleDragChange(_ value: DragGesture.Value) {
        // Thumb position relative to the button's center
        let dx = value.location.x - sizes.captureButtonSize / 2
        let dy = value.location.y - sizes.captureButtonSize / 2

        // Thumb bearing: 0° = 12 o'clock, increasing clockwise. Only its change
        // between frames matters now — the knob turns by how far the thumb
        // travels, so where it first landed carries no meaning.
        let bearing = (atan2(dy, dx) * 180 / .pi + 90 + 360).truncatingRemainder(dividingBy: 360)

        switch exposureVM.activeControl {
        case .iso:
            exposureVM.updateISO(bearing: bearing)

        case .shutter:
            exposureVM.updateShutter(bearing: bearing)

        case .none:
            // First frame: latch the ring under the thumb and take a reference
            // bearing, without moving anything.
            let control: ExposureControl = hypot(dx, dy) < sizes.isoZoneRadius ? .iso : .shutter
            exposureVM.beginDrag(control: control, bearing: bearing)
        }
    }

    private func handleDragEnd() {
        switch exposureVM.activeControl {
        case .iso: TutorialTip.iso.markDone()
        case .shutter: TutorialTip.shutterSpeed.markDone()
        case .none: break
        }

        // Delegate to ViewModel
        exposureVM.resetActiveControl()
    }
}
