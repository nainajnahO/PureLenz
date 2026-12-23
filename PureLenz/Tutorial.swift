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

/// One step of the tutorial. TipKit remembers, across launches, which steps are
/// done; the control a step teaches marks it done when the gesture is performed.
nonisolated struct TutorialTip: Tip {
    let id: String
    let title: Text
    let message: Text?
    let image: Image?

    private init(_ id: String, title: LocalizedStringKey, message: LocalizedStringKey, symbol: String) {
        self.id = id
        self.title = Text(title)
        self.message = Text(message)
        self.image = Image(systemName: symbol)
    }

    /// The user performed the gesture, whether or not the tip was showing.
    func markDone() {
        invalidate(reason: .actionPerformed)
    }

    // MARK: - First launch

    static let takePhoto = TutorialTip(
        "takePhoto",
        title: "Take a photo",
        message: "Tap the button to save a RAW photo.",
        symbol: "camera"
    )
    static let iso = TutorialTip(
        "iso",
        title: "Set the ISO",
        message: "Drag the white dot around the button.",
        symbol: "dial.low"
    )
    static let shutterSpeed = TutorialTip(
        "shutterSpeed",
        title: "Set the shutter speed",
        message: "Drag the yellow dot around the outer edge.",
        symbol: "timer"
    )
    static let focus = TutorialTip(
        "focus",
        title: "Focus",
        message: "Tap anything in the picture to focus on it.",
        symbol: "scope"
    )
    static let autoExposure = TutorialTip(
        "autoExposure",
        title: "Let PureLenz set the exposure",
        message: "Hold the small button. It gets better as you take more photos.",
        symbol: "sparkles"
    )

    // MARK: - The next time the app is opened

    static let rawPreview = TutorialTip(
        "rawPreview",
        title: "Preview the RAW",
        message: "Tap the small button to see the shot without saving it.",
        symbol: "eye"
    )
    static let track = TutorialTip(
        "track",
        title: "Follow a subject",
        message: "Hold on a face or an object to keep it in focus. Keep holding to follow its light too.",
        symbol: "dot.viewfinder"
    )
    static let framing = TutorialTip(
        "framing",
        title: "See the whole photo",
        message: "The photo is wider than the screen. Tap here to see all of it.",
        symbol: "rectangle.dashed"
    )
}

/// Decides which step is showing. The essentials run on first launch; the rest
/// wait until the app is opened again, so the first launch stays short.
@Observable
final class Tutorial {
    private static let essentials: [TutorialTip] = [.takePhoto, .iso, .shutterSpeed, .focus, .autoExposure]
    private static let extras: [TutorialTip] = [.rawPreview, .track, .framing]

    private let essentialsGroup = TipGroup(.ordered) { for tip in essentials { tip } }
    private let extrasGroup = TipGroup(.ordered) { for tip in extras { tip } }

    /// Fixed for as long as the app stays open, so finishing the essentials
    /// does not run straight on into the extras.
    private var isShowingExtras = false

    private let autoExposure: AutoExposureCoordinator

    init(autoExposure: AutoExposureCoordinator) {
        self.autoExposure = autoExposure

        Task {
            // TipKit loads its progress in the background after launch, step by
            // step. Until then a step reads as pending, even a finished one.
            for tip in Self.essentials {
                for await status in tip.statusUpdates where status != .pending {
                    break
                }
            }
            chooseGroup()
        }
    }

    /// The step to show on a control that teaches `candidates`, if it is the
    /// turn of one of them. Nothing shows until the startup exposure has
    /// settled: it turns both dials, and a tip saying "drag this dot" must not
    /// point at a dot that is moving by itself. That also keeps tips from
    /// appearing before the camera is allowed and running.
    func tip(_ candidates: TutorialTip...) -> TutorialTip? {
        guard autoExposure.isStartupExposureSettled else { return nil }
        let current = (isShowingExtras ? extrasGroup : essentialsGroup).currentTip
        return candidates.first { $0.id == current?.id }
    }

    func handleScenePhaseChange(_ newPhase: ScenePhase) {
        switch newPhase {
        case .background:
            chooseGroup()
        case .active:
            restartIfRequested()
        default:
            break
        }
    }

    private func chooseGroup() {
        isShowingExtras = Self.essentials.allSatisfy {
            if case .invalidated = $0.status { true } else { false }
        }
    }

    /// Settings app → Show Tutorial Again. Settings can only store a value, so
    /// the app acts on it, and switches it back off, on return.
    private func restartIfRequested() {
        guard UserDefaults.standard.bool(forKey: "showTutorialAgain") else { return }
        UserDefaults.standard.set(false, forKey: "showTutorialAgain")

        Task {
            for tip in Self.essentials + Self.extras {
                await tip.resetEligibility()
            }
            isShowingExtras = false
        }
    }
}
