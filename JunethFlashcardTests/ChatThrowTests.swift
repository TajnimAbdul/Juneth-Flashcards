import SwiftUI
import Testing
@testable import JunethFlashcard

struct ChatThrowTests {
    private let wall = ChatWall(card: 706, chat: 742)

    @Test func theCardFollowsThePointerUpToTheChat() {
        #expect(wall.gap == 36)
        for pointer in [-300, -20, 0, 20, 36] as [CGFloat] { #expect(wall.travel(pointer) == pointer) }
        // Then it's held back more and more, and never gets further than this.
        var last = wall.travel(36)
        for pointer in stride(from: CGFloat(40), to: 900, by: 10) {
            let travel = wall.travel(pointer)
            #expect(travel >= last && travel <= wall.deepest && travel < pointer)
            last = travel
        }
        #expect(wall.pressure(at: 0) == 0 && wall.pressure(at: wall.deepest) == 1)
    }

    /// In a small window, the chat is over the card.
    @Test func aChatOverTheCardIsPushedAtOnce() {
        let wall = ChatWall(card: 800, chat: 700)
        #expect(wall.gap == 0 && wall.bulge(at: 0) == 0 && wall.shift(at: 0) == 0)
        #expect(!wall.isPushed(by: 20) && wall.isPushed(by: 60))
        #expect(wall.travel(-50) == -50 && wall.bulge(at: -50) == 0)
    }

    @Test func theGlassMeetsTheCardAndIsThenDented() {
        #expect(wall.bulge(at: 0) == 0 && wall.bulge(at: -100) == 0)
        var hasBulged = false
        for travel in stride(from: CGFloat(0), through: wall.deepest, by: 0.5) {
            let bulge = wall.bulge(at: travel)
            hasBulged = hasBulged || bulge > 6
            // Never into the card, and what the dent doesn't take, the whole chat moves by.
            #expect(bulge <= max(0, wall.gap - travel))
            if travel > wall.gap { #expect(abs(wall.shift(at: travel) - bulge - (travel - wall.gap)) < 0.001) }
        }
        #expect(hasBulged)
    }

    @Test func onlyAThrowOrAPushHits() {
        func hits(_ width: CGFloat, _ height: CGFloat = 0, to predicted: CGFloat, speed: CGFloat, down: CGFloat = 0) -> Bool {
            wall.isHit(from: CGSize(width: width, height: height), predicted: CGSize(width: predicted, height: height), velocity: CGSize(width: speed, height: down))
        }
        #expect(hits(90, to: 90, speed: 0))
        #expect(hits(25, to: 400, speed: 1500))
        #expect(!hits(25, to: 25, speed: 0))
        #expect(!hits(25, to: 60, speed: 200))
        #expect(!hits(25, to: 400, speed: 900, down: 2000))
        #expect(!hits(-100, to: 200, speed: 1200))
        #expect(!hits(-200, to: -500, speed: -2000))
    }

    @Test func theEdgeBulgesAndItsCornersStay() {
        let rect = CGRect(x: 0, y: 0, width: 400, height: 700)
        func path(_ depth: CGFloat, y: CGFloat = 350) -> Path { BulgingRectangle(radius: 24, bulge: GlassBulge(depth: depth, y: y, reach: 200)).path(in: rect) }
        #expect(path(0) == RoundedRectangle(cornerRadius: 24).path(in: rect))
        #expect(abs(path(14).boundingRect.minX + 14) < 0.5 && path(14).contains(CGPoint(x: -10, y: 350)))
        #expect(!path(-9).contains(CGPoint(x: 5, y: 350)) && path(-9).contains(CGPoint(x: 12, y: 350)))
        for depth in [14, -9] as [CGFloat] {
            for y in [-200, 0, 350, 700, 1200] as [CGFloat] {
                let path = path(depth, y: y)
                #expect(abs(path.boundingRect.minY) < 0.5 && abs(path.boundingRect.maxY - 700) < 0.5 && abs(path.boundingRect.maxX - 400) < 0.5)
                #expect(path.contains(CGPoint(x: 200, y: 350)) && !path.contains(CGPoint(x: 1, y: 1)) && path.contains(CGPoint(x: 1, y: 660)))
            }
        }
    }

    /// However high or low the card is, the edge has no kink next to its corners.
    @Test(arguments: [14, -9] as [CGFloat], [CGFloat(300), 500, 700]) func theEdgeIsAlwaysSmooth(depth: CGFloat, height: CGFloat) {
        for y in stride(from: CGFloat(-300), through: height + 300, by: 10) {
            let path = BulgingRectangle(radius: 24, bulge: GlassBulge(depth: depth, y: y, reach: 200)).path(in: CGRect(x: 0, y: 0, width: 400, height: height))
            // Where the edge is, a point at a time, between the corners.
            let edge = stride(from: CGFloat(40), through: height - 40, by: 4).map { y in
                stride(from: CGFloat(-16), through: 12, by: 0.1).first { path.contains(CGPoint(x: $0, y: y)) } ?? 12
            }
            let steepest = zip(edge, edge.dropFirst()).map { abs($1 - $0) / 4 }.max() ?? 0
            #expect(steepest < 0.26, "\(steepest) with the card at \(y)")
        }
    }
}
