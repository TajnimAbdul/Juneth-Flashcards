import CoreGraphics
import Foundation
import Testing
@testable import JunethFlashcard

struct DissolveMaskTests {
    @Test func revealSpreadsOutFromTheCard() throws {
        let card = CGPoint(x: 0.5, y: 0.5)
        #expect(try alpha(atCardWith: 0.4, card) == 255)
        #expect(try alpha(inCornerWith: 0.4, card) == 0)
        #expect(try alpha(inCornerWith: 1, card) == 255)
    }

    @Test func revealGrowsWithProgress() throws {
        let coverage = try [0.1, 0.3, 0.5, 0.7, 0.9].map { progress in
            try alphas(progress, CGPoint(x: 0.5, y: 0.5)).values.reduce(0) { $0 + Int($1) }
        }
        #expect(coverage == coverage.sorted() && Set(coverage).count == coverage.count)
    }

    private func alpha(atCardWith progress: Double, _ card: CGPoint) throws -> UInt8 {
        let mask = try alphas(progress, card)
        return mask.values[mask.height / 2 * mask.width + mask.width / 2]
    }

    private func alpha(inCornerWith progress: Double, _ card: CGPoint) throws -> UInt8 {
        try #require(try alphas(progress, card).values.first)
    }

    private func alphas(_ progress: Double, _ card: CGPoint) throws -> (values: [UInt8], width: Int, height: Int) {
        let image = try #require(DissolveMask.image(progress: progress, center: card, aspect: 1.5))
        let bytes = [UInt8](try #require(image.dataProvider?.data) as Data)
        return (stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }, image.width, image.height)
    }
}
