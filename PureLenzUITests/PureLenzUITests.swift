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

import XCTest

/// Drives the real app on a real iPhone. The app cannot build for the simulator
/// (CreateML), and there is no camera there anyway.
///
/// Keep the phone unlocked with the back camera uncovered. No test takes a
/// photo, so running these leaves the photo library alone.
///
/// Has its own scheme, which builds Release: debug builds run several times
/// slower, so their performance numbers mean nothing.
///
///     xcodebuild test -scheme PureLenzUITests -destination 'platform=iOS,id=<device>'
@MainActor
final class PureLenzUITests: XCTestCase {
    private let app = XCUIApplication()

    private var captureButton: XCUIElement { app.buttons["Capture photo"] }

    override func setUp() async throws {
        continueAfterFailure = false
    }

    // MARK: - Behaviour

    /// Ten cold launches, each of which must reach a live picture. Guards the
    /// session-start race behind the black viewfinder (#47), which only struck
    /// on some launches.
    func testViewfinderIsLiveAfterEveryColdLaunch() {
        for launch in 1...10 {
            app.terminate()
            app.launch()
            XCTAssertTrue(
                viewfinderShowsPicture(within: 5),
                "Viewfinder still blank 5s after cold launch \(launch). Is the back camera covered?"
            )
        }
    }

    func testDialsChangeExposure() {
        launchAndSettle()

        // Inner ring is ISO, outer ring is shutter speed: where the drag starts
        // picks the dial (`UIConstants.buttonSizes`).
        assertDialTurns("ISO", ringRadius: 0.25)
        assertDialTurns("Shutter speed", ringRadius: 0.45)
    }

    // MARK: - Performance

    func testLaunchPerformance() {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            app.launch()
        }
    }

    /// The water ripple, kept moving by the same taps every time.
    func testTapToFocusPerformance() {
        launchAndSettle()

        measureApp {
            for step in 0..<10 {
                let isLeft = step.isMultiple(of: 2)
                viewfinder(x: isLeft ? 0.3 : 0.7, y: 0.25 + 0.04 * Double(step)).tap()
            }
        }
    }

    /// A hold deep enough to reach follow-metering, then three seconds of
    /// tracking. With nothing trackable mid-frame the hold stays a tap, so point
    /// the camera at a face or a distinct object for a meaningful number.
    func testHoldToTrackPerformance() {
        launchAndSettle()

        measureApp {
            viewfinder(x: 0.5, y: 0.4).press(forDuration: 2.5)
            Thread.sleep(forTimeInterval: 3)
            // The next tap is what ends tracking.
            viewfinder(x: 0.2, y: 0.25).tap()
        }
    }

    // MARK: - Helpers

    /// Launch, then wait out the startup exposure, which turns both dials.
    private func launchAndSettle() {
        app.launch()
        XCTAssertTrue(captureButton.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 3)
    }

    private func measureApp(_ block: () -> Void) {
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(
            metrics: [
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app),
                XCTHitchMetric(application: app)
            ],
            options: options,
            block: block
        )
    }

    private func viewfinder(x: Double, y: Double) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    /// Turn a dial a quarter clockwise and back, and check the two ends differ.
    /// Comparing the ends rather than the start holds even when the dial begins
    /// against its wall.
    private func assertDialTurns(_ name: String, ringRadius: Double) {
        let dial = app.otherElements[name]
        XCTAssertTrue(dial.exists, "No \(name) dial")

        let top = captureButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 - ringRadius))
        let right = captureButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + ringRadius, dy: 0.5))

        top.press(forDuration: 0, thenDragTo: right)
        let clockwise = dial.value as? String
        right.press(forDuration: 0, thenDragTo: top)
        let counterclockwise = dial.value as? String

        XCTAssertNotNil(clockwise)
        XCTAssertNotEqual(clockwise, counterclockwise, "\(name) did not change")
    }

    /// Whether the middle of the screen, clear of every control, shows anything
    /// but one flat colour. A stopped session leaves it plain black.
    private func viewfinderShowsPicture(within timeout: TimeInterval) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        repeat {
            let screenshot = XCUIScreen.main.screenshot()
            if let screen = screenshot.image.cgImage, brightnessRange(of: screen) > 10 {
                // Kept in the results, so what counted as live can be looked at.
                let attachment = XCTAttachment(screenshot: screenshot)
                attachment.lifetime = .keepAlways
                add(attachment)
                return true
            }
        } while Date.now < deadline
        return false
    }

    /// Difference between the brightest and darkest patch (0...255) mid-screen.
    private func brightnessRange(of screen: CGImage) -> Int {
        let width = Double(screen.width), height = Double(screen.height)
        let middle = CGRect(x: width * 0.1, y: height * 0.3, width: width * 0.6, height: height * 0.3)
        let side = 16
        var patches = [UInt8](repeating: 0, count: side * side)

        guard let crop = screen.cropping(to: middle),
              let context = CGContext(
                data: &patches, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
              ) else { return 0 }
        context.draw(crop, in: CGRect(x: 0, y: 0, width: side, height: side))

        return Int(patches.max() ?? 0) - Int(patches.min() ?? 0)
    }
}
