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

import Foundation

/// Manual-exposure policy caps. Applied once, in CameraService's session
/// configuration, on top of the device-reported exposure range — the clamped
/// range is then the single source that the knob mapping, the AI ramp, and
/// setCustomExposure all read.
enum CameraConstants {
    /// Fastest shutter speed exposed to manual control (1/4000 s).
    static let fastestManualShutter: Double = 1.0 / 4000.0

    /// Slowest shutter speed exposed to manual control (1/2 s) — a UX cap,
    /// not a hardware limit; longer exposures aren't practical handheld.
    static let slowestManualShutter: Double = 1.0 / 2.0
}

/// On-device ML artifacts: the two trained model files and the recorded
/// training dataset. Named in one place so the writer (ModelTrainer), the
/// reader (AutoExposureManager), and the recorder (TrainingDataManager) can
/// never disagree.
///
/// Two suffixes, bumped for two different reasons:
///
/// - The **model** suffix marks the feature schema the installed models were
///   trained with — V4 is 16 features (V3's 14 plus `spotLuminance` and
///   `hasSpotMeter`) with log2-space targets. Any change to the feature set,
///   to what a feature means, or to the target space makes previously trained
///   models incompatible, so bump it: the old files are simply never read
///   again, `modelsInstalled` turns false, and the next charge retrains from
///   the dataset. The old files stay in Documents until deleted by hand.
/// - The **dataset** suffix marks the on-disk sample format. It stays put
///   when the schema grows in a way existing samples can express — a column
///   that can be filled in from what they already hold, or recomputed from
///   their thumbnails (see `thumbnailDirectoryURL`) — and is bumped only for a
///   change no migration can express, accepting that the samples are lost.
enum MLFiles {
    /// Compiled ISO regressor installed in the Documents directory.
    static var isoModelURL: URL {
        URL.documentsDirectory.appendingPathComponent("ISORegressorV4.mlmodelc")
    }

    /// Compiled shutter regressor installed in the Documents directory.
    static var shutterModelURL: URL {
        URL.documentsDirectory.appendingPathComponent("ShutterRegressorV4.mlmodelc")
    }

    /// Recorded training samples.
    static var trainingDataURL: URL {
        URL.documentsDirectory.appendingPathComponent("trainingDataV3.json")
    }

    /// Whether both compiled models are present on disk.
    ///
    /// Two `stat` calls, cheap enough to ask on the launch path. Distinct from
    /// "a model is loaded": the load is asynchronous, so this answers the
    /// question during the window where `state` is still `.loading`.
    static var modelsInstalled: Bool {
        FileManager.default.fileExists(atPath: isoModelURL.path)
            && FileManager.default.fileExists(atPath: shutterModelURL.path)
    }

    /// Directory holding one JPEG per training sample: the downsampled buffer
    /// feature extraction actually analysed, kept as raw material.
    ///
    /// Deliberately *not* version-suffixed, and that is the whole point. The
    /// features derived from a frame go stale when the schema changes; the frame
    /// itself never does. Keeping the pixels means a new feature can be computed
    /// for samples recorded before it existed.
    ///
    /// That backfill is an **in-place migration of the current dataset** —
    /// recompute the new column for the existing samples and save them back
    /// under the same name. It is the alternative to bumping the suffix, not a
    /// thing that happens across a bump: a bump leaves the labels behind in the
    /// old `trainingData*.json`, which nothing reads, so a re-extraction has no
    /// exposure values to go with the frames. Bumping remains the right move
    /// for a change no migration can express — it just means accepting the
    /// reset, thumbnails included.
    ///
    /// To recompute a column, decode the JPEG with `CIImage(data:)` and pass it to
    /// `SceneFeatureExtractor.extract` with the sample's own `userChosenISO`,
    /// `userChosenShutterSeconds` and `meteringPoint` — what the extractor was
    /// originally given. Two rules:
    ///
    /// - **Splice in the new column; do not overwrite the stored ones.** `extract`
    ///   returns a whole `SceneFeatures`, and the stored values were measured from
    ///   the original full-resolution frame, not from a JPEG.
    /// - Recompute it for *every* sample, not only those predating it. A column
    ///   that is JPEG-derived for old rows and frame-derived for new ones varies
    ///   with sample age, which is a correlation the trees can pick up.
    ///
    /// Stored beside the dataset rather than inside it because these are cold:
    /// written once, read only during a migration, while `trainingDataURL` is
    /// decoded in full at every launch.
    static var thumbnailDirectoryURL: URL {
        URL.documentsDirectory.appendingPathComponent("SampleThumbnails", isDirectory: true)
    }
}

/// Perceptual luminance weights and tonal-range thresholds used by feature extraction.
enum LuminanceConstants {
    /// Rec. 709 luma coefficient for the red channel.
    static let rec709Red: Float = 0.2126

    /// Rec. 709 luma coefficient for the green channel.
    static let rec709Green: Float = 0.7152

    /// Rec. 709 luma coefficient for the blue channel.
    static let rec709Blue: Float = 0.0722

    /// Pixels below this normalized luminance are counted as crushed shadows.
    static let clippedShadowsThreshold: Float = 0.02

    /// Pixels above this normalized luminance are counted as blown highlights.
    static let clippedHighlightsThreshold: Float = 0.98

    /// Upper bound of the shadows histogram bin (normalized luminance).
    static let shadowsUpperBound: Float = 0.25

    /// Upper bound of the midtones histogram bin (normalized luminance).
    static let midtonesUpperBound: Float = 0.75

    /// Floor applied to mean luminance before taking log2 in the scene-light
    /// computation, so an all-black frame stays finite.
    static let sceneLightLuminanceFloor: Float = 1e-4

    /// Floor applied to the ISO × shutter product before taking log2 in the
    /// scene-light computation, so a degenerate exposure stays finite.
    static let sceneLightExposureFloor: Double = 1e-9
}

/// Tuning constants for manual exposure gesture feedback.
enum ExposureControlConstants {
    /// Angular drag velocity (deg/sec) that maps to full-intensity rumble.
    /// Anything faster is clamped to 1.0.
    static let maxRumbleVelocity: Double = 500.0

    /// Arc the knob sweeps from minimum to maximum.
    ///
    /// Deliberately less than a full turn. A circle has no ends but the exposure
    /// range does, so mapping the range onto 360° put minimum and maximum at the
    /// same bearing — one ISO detent apart — and a nudge past the top silently
    /// flipped ISO 6400 to 32. The remaining 60° is the wall at 12 o'clock that
    /// keeps the two ends from being the same place.
    static let sweepDegrees: Double = 300.0
}
