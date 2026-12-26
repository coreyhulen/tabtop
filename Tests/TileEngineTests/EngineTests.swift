// SPDX-License-Identifier: MIT

import AppKit
import XCTest
@testable import TileEngine

final class EngineTests: XCTestCase {
    private func ownWorker() -> (AppWorker, ManagedWindow) {
        let worker = AppWorker(app: .current)
        return (worker, ManagedWindow(id: 1, frame: .zero, element: worker.element))
    }

    func testJobsRunInOrderAndFinishAfterStop() {
        let (worker, _) = ownWorker()
        let seen = Collector<Int>()
        let done = expectation(description: "all jobs")
        for index in 0..<1000 { worker.submit { seen.add(index) } }
        worker.submit { done.fulfill() }
        worker.stop()
        wait(for: [done], timeout: 5)
        XCTAssertEqual(seen.values, Array(0..<1000))
    }

    func testBusyAppDoesNotHoldUpTheSwitchAndItsOldMovesAreDropped() {
        let engine = Engine()
        let (worker, window) = ownWorker()
        let release = DispatchSemaphore(value: 0)
        let moved = Collector<Int>()
        worker.submit { release.wait() }

        let old = engine.supersedeMoves()
        let result = engine.perform([Move(worker: worker, window: window, target: .zero)], limit: 0.05, epoch: old) { _, _, _ in
            moved.add(old)
        }
        XCTAssertEqual(result.late, [worker.pid])
        XCTAssertLessThan(result.milliseconds, 500)

        let new = engine.supersedeMoves()
        release.signal()
        _ = engine.perform([Move(worker: worker, window: window, target: .zero)], limit: 5, epoch: new) { _, _, _ in
            moved.add(new)
        }
        XCTAssertEqual(moved.values, [new])
        worker.stop()
    }

    func testManySwitchesFromManyThreads() {
        let engine = Engine()
        let workers = (0..<6).map { _ in ownWorker() }
        DispatchQueue.concurrentPerform(iterations: 200) { index in
            let (worker, window) = workers[index % workers.count]
            _ = engine.perform([Move(worker: worker, window: window, target: .zero)], limit: 1, epoch: engine.supersedeMoves())
        }
        workers.forEach { $0.0.stop() }
    }

    func testOnlyDialogsThatDoNotStayAboveEverythingStayWithTheirApp() {
        let normal = Int(CGWindowLevelForKey(.normalWindow))
        let modal = Int(CGWindowLevelForKey(.modalPanelWindow))
        let floating = Int(CGWindowLevelForKey(.floatingWindow))
        XCTAssertTrue(AppWorker.staysWithItsApp(isModal: false, hasCloseButton: true, level: normal))
        XCTAssertTrue(AppWorker.staysWithItsApp(isModal: true, hasCloseButton: false, level: modal))
        XCTAssertFalse(AppWorker.staysWithItsApp(isModal: false, hasCloseButton: false, level: normal))
        XCTAssertFalse(AppWorker.staysWithItsApp(isModal: false, hasCloseButton: true, level: floating))
        XCTAssertFalse(AppWorker.staysWithItsApp(isModal: true, hasCloseButton: true, level: nil))
    }
}
