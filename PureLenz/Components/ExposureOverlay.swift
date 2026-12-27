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

struct ExposureOverlay: View {
    // The models rather than their values: the exposure is then only read, and
    // this only re-rendered by it, while a dial is actually being turned.
    let exposureVM: ExposureControlViewModel
    let cameraService: CameraService

    private var textRotation: Angle {
        switch cameraService.deviceOrientation {
        case .landscapeLeft:
            return .degrees(90)
        case .landscapeRight:
            return .degrees(-90)
        case .portraitUpsideDown:
            return .degrees(180)
        default:
            return .degrees(0)
        }
    }

    var body: some View {
        if let active = exposureVM.activeControl {
            let isISO = active == .iso
            // Deliberately String(format:) rather than a locale-aware FormatStyle:
            // the HUD is a fixed-format monospaced readout.
            let value = isISO
                ? String(format: "%.0f", cameraService.currentISO)
                : String(format: "1/%.0f", 1.0 / cameraService.currentShutterSpeed)

            Group {
                if cameraService.deviceOrientation.isLandscape {
                    // Landscape: stack vertically (short prefix on top)
                    VStack(spacing: 2) {
                        Text(isISO ? "ISO:" : "Shutter:")
                        Text(value)
                    }
                } else {
                    // Portrait: horizontal text
                    Text(isISO ? "ISO: \(value)" : "Shutter Speed: \(value)")
                }
            }
            .font(.system(size: 18, weight: .medium, design: .monospaced))
            .foregroundStyle(isISO ? .white : .yellow)
            .rotationEffect(textRotation)
            .allowsHitTesting(false)
        }
    }
}
