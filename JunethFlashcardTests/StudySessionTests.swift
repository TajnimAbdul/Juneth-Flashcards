import Foundation
import Testing
@testable import JunethFlashcard

@MainActor
struct StudySessionTests {
    private let ids = (0..<3).map { _ in UUID() }

    @Test func startsAtTheChosenCardAndKeepsTheRestInOrder() {
        let session = StudySession(cards: ids, startingAt: ids[1])
        #expect(session.queue == [ids[1], ids[2], ids[0]])
        #expect(session.activeID == ids[1])
    }

    @Test func goodFinishesTheCard() {
        let session = StudySession(cards: ids)
        session.isFlipped = true
        #expect(session.rate(.good) == .reviewed)
        #expect(session.queue == [ids[1], ids[2]])
        #expect(session.reviewed == [ids[0]])
        #expect(session.activeID == ids[1])
        #expect(!session.isFlipped)
    }

    @Test func againSendsTheCardToTheBack() {
        let session = StudySession(cards: ids)
        #expect(session.rate(.again) == .requeued)
        #expect(session.queue == [ids[1], ids[2], ids[0]])
        #expect(session.reviewed.isEmpty)
    }

    @Test func secondHardInARowFinishesTheCard() {
        let session = StudySession(cards: [ids[0]])
        #expect(session.rate(.hard) == .requeued)
        #expect(session.rate(.hard) == .reviewed)
        #expect(session.isComplete)
    }

    @Test func againResetsTheHardCount() {
        let session = StudySession(cards: [ids[0]])
        session.rate(.hard)
        session.rate(.again)
        #expect(session.rate(.hard) == .requeued)
    }

    @Test func revisitedCardIsNeverInBothLists() {
        let session = StudySession(cards: ids)
        session.rate(.good)
        session.select(ids[0])
        session.rate(.again)
        #expect(session.queue == [ids[1], ids[2], ids[0]])
        #expect(session.reviewed.isEmpty)
    }

    @Test func restartBringsEveryCardBack() {
        let session = StudySession(cards: ids)
        for _ in ids { session.rate(.easy) }
        #expect(session.isComplete)
        session.restart()
        #expect(session.queue == ids)
        #expect(session.activeID == ids[0])
    }

    @Test func addedCardJoinsTheEndOfTheQueueAndComesUp() {
        let session = StudySession(cards: ids)
        session.isFlipped = true
        let new = UUID()
        session.add(new)
        #expect(session.queue == ids + [new])
        #expect(session.activeID == new)
        #expect(!session.isFlipped)
        session.restart()
        #expect(session.queue == ids + [new])
    }

    @Test func removedCardStaysAwayAfterARestart() {
        let session = StudySession(cards: ids)
        session.remove(ids[1])
        #expect(session.queue == [ids[0], ids[2]])
        session.restart()
        #expect(session.queue == [ids[0], ids[2]])
    }

    @Test func deletingTheCardOnTheStageBringsUpTheNextOne() {
        let session = StudySession(cards: ids)
        session.select(ids[1])
        session.isFlipped = true
        session.delete(ids[1])
        #expect(session.queue == [ids[0], ids[2]])
        #expect(session.activeID == ids[2])
        #expect(!session.isFlipped)
        // The last in the queue is followed by the first.
        session.delete(ids[2])
        #expect(session.activeID == ids[0])
        session.delete(ids[0])
        #expect(session.isComplete)
        #expect(session.isEmpty)
    }

    @Test func deletingAReviewedCardGoesBackToTheQueue() {
        let session = StudySession(cards: ids)
        session.rate(.good)
        session.select(ids[0])
        session.delete(ids[0])
        #expect(session.reviewed.isEmpty)
        #expect(session.activeID == ids[1])
    }

    @Test func deletingTheLastCardLeftCompletesTheQueue() {
        let session = StudySession(cards: [ids[0], ids[1]])
        session.rate(.good)
        session.delete(ids[1])
        #expect(session.isComplete)
        #expect(!session.isEmpty)
    }

    @Test func deletingAnotherCardLeavesTheStageAlone() {
        let session = StudySession(cards: ids)
        session.isFlipped = true
        session.delete(ids[2])
        #expect(session.activeID == ids[0])
        #expect(session.isFlipped)
    }

    @Test func emptyDeckWaitsForItsFirstCard() {
        let session = StudySession(cards: [], deckID: UUID())
        #expect(session.isEmpty)
        #expect(session.isComplete)
        session.add(ids[0])
        #expect(!session.isEmpty)
        #expect(session.activeID == ids[0])
    }
}
