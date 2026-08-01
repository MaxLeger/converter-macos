import Foundation
import XCTest
@testable import ConverterCore

@MainActor
final class AnalysisModelTests: XCTestCase {
    func testSelectingCompletedDownloadDoesNotStartAnalysis() async throws {
        let runner = RecordingAnalysisRunner()
        let model = AnalysisModel(pipelineFactory: { runner })
        let artifact = DownloadedArtifact(
            url: URL(fileURLWithPath: "/tmp/Layered Demo.mp4")
        )

        model.select(artifact)

        XCTAssertEqual(model.state, .ready)
        XCTAssertEqual(model.selectedURL, artifact.url)
        XCTAssertFalse(model.isRunning)
        let initialRunCount = await runner.runCount
        XCTAssertEqual(initialRunCount, 0)
    }

    func testExplicitStartRunsAnalysisAndPublishesExport() async throws {
        let runner = RecordingAnalysisRunner()
        let model = AnalysisModel(pipelineFactory: { runner })
        model.select(URL(fileURLWithPath: "/tmp/Layered Demo.mp4"))

        model.start()
        try await waitUntil { model.state == .completed }

        let completedRunCount = await runner.runCount
        XCTAssertEqual(completedRunCount, 1)
        XCTAssertEqual(model.progress, 1)
        XCTAssertEqual(model.exportURL?.lastPathComponent, "Demo Analysis")
        XCTAssertFalse(model.isRunning)
    }

    func testCancelUsesAnalysisRunnerWithoutChangingSelection() async throws {
        let runner = RecordingAnalysisRunner(suspends: true)
        let model = AnalysisModel(pipelineFactory: { runner })
        let selected = URL(fileURLWithPath: "/tmp/Layered Demo.mp4")
        model.select(selected)
        model.start()
        try await waitUntil { model.state == .running }

        model.cancel()
        try await waitUntil { model.state == .cancelled }

        XCTAssertEqual(model.selectedURL, selected)
        let runnerWasCancelled = await runner.wasCancelled
        XCTAssertTrue(runnerWasCancelled)
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @escaping @MainActor () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while !condition() {
            if clock.now >= deadline {
                XCTFail("Timed out waiting for model state")
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

private actor RecordingAnalysisRunner: AnalysisRunning {
    private(set) var runCount = 0
    private(set) var wasCancelled = false
    private let suspends: Bool

    init(suspends: Bool = false) {
        self.suspends = suspends
    }

    func run(
        source: URL,
        progress: @escaping @Sendable (AnalysisProgress) async -> Void
    ) async throws -> AnalysisCompletion {
        runCount += 1
        await progress(
            AnalysisProgress(stage: .validate, fraction: 0.2, message: "Validating")
        )
        if suspends {
            try await Task.sleep(for: .seconds(10))
        }
        await progress(
            AnalysisProgress(stage: .complete, fraction: 1, message: "Complete")
        )
        return AnalysisCompletion(
            exportURL: URL(fileURLWithPath: "/tmp/Demo Analysis", isDirectory: true),
            result: TestFixtures.analysisResult()
        )
    }

    func cancel() async {
        wasCancelled = true
    }
}
