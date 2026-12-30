import Foundation
import Testing
@testable import AppleCore

struct WaitingFigureTests {
    private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

    @Test func eachLineHasItsPairOfPictures() throws {
        #expect(WaitingFigure.names.count == PlaybackWait.opening.count)
        let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../native/home-art/wait").standardizedFileURL
        let files = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".png") })
        #expect(files == Set(WaitingFigure.names.flatMap { [$0 + "-a.png", $0 + "-b.png"] }))
        var wait = PlaybackWait()
        for turn in 0..<8 {
            let look = wait.look(now: Double(turn), at: .server), words = try #require(look); _ = wait.look(now: Double(turn) + 0.5, at: nil)
            #expect(words.turn == turn % 6); #expect(words.text == PlaybackWait.opening[turn % 6])
        }
        var film = PlaybackWait()
        for step in PlaybackWait.Step.allCases {
            _ = film.look(now: 0, at: nil); _ = film.look(now: 1, at: step)
            #expect(film.look(now: 2, at: step)?.starts == (step.opens || step == .next), "She stands on the black only: \(step)")
        }
        #expect(WaitingFigure.name(turn: 0) == "bbq"); #expect(WaitingFigure.name(turn: 5) == "popcorn")
        #expect(WaitingFigure.name(turn: nil) == "run"); #expect(WaitingFigure.name(turn: 9) == "run")
    }

    @Test func sheMovesFromTheFirstMomentAndNeverStops() {
        for name in WaitingFigure.names {
            var before = WaitingFigure.pose(at: 0, name: name)
            #expect(near(before.height, 0.86) && near(before.width, 1.10), "She plops in")
            for step in 1...600 {
                let pose = WaitingFigure.pose(at: Double(step) / 30, name: name)
                #expect(pose != before, "\(name) at \(step)"); before = pose
                #expect((0.85...1.06).contains(pose.height) && (0.94...1.11).contains(pose.width) && abs(pose.lean) <= 0.018)
            }
        }
    }

    @Test func thePictureChangesWhereSheIsWidestAndHighest() {
        func changes(_ name: String) -> [Double] {
            var result: [Double] = [], last = WaitingFigure.pose(at: 0, name: name).second
            #expect(!last, "She comes with the first picture")
            for step in 1...480 {
                let t = Double(step) / 100 + 0.001, now = WaitingFigure.pose(at: t, name: name).second
                if now != last { result.append((t * 100).rounded() / 100); last = now }
            }
            return result
        }
        #expect(changes("bbq") == [0.4, 1.2, 2.0, 2.8, 3.6, 4.4])
        #expect(changes("run") == [0.4, 0.8, 1.2, 1.6, 2.0, 2.4, 2.8, 3.2, 3.6, 4.0, 4.4, 4.8])
        #expect(near(WaitingFigure.pose(at: 0.4, name: "bbq").width, 1.03)); #expect(near(WaitingFigure.pose(at: 0.4, name: "bbq").height, 0.97))
        #expect(near(WaitingFigure.pose(at: 1.2, name: "bbq").height, 1.03)); #expect(near(WaitingFigure.pose(at: 0.8, name: "bbq").lean, 0.018))
    }

    @Test func sheOvershootsOnce() {
        let heights = stride(from: 0.0, to: WaitingFigure.plop, by: 0.004).map { t in
            WaitingFigure.pose(at: t, name: "bbq").height / (1 - 0.030 * sin(2 * .pi * t / WaitingFigure.breath))
        }
        let top = heights.max()!
        #expect(top > 1.02 && top < 1.06)
        #expect(zip(heights, heights.dropFirst()).filter { ($0 - 1) * ($1 - 1) < 0 }.count == 1)
    }
}
