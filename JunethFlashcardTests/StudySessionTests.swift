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

    /// The card is thrown left when it's requeued, and right when it's reviewed.
    @Test(arguments: [true, false])
    func onlyCardsThrownLeftComeBack(isReview: Bool) throws {
        let session = StudySession(cards: ids, deckID: isReview ? nil : UUID())
        let ratings: [Card.ID: [Rating]] = [ids[0]: [.again, .again, .good], ids[1]: [.easy], ids[2]: [.hard, .hard]]
        var shown: [Card.ID: Int] = [:]
        var thrownRight: Set<Card.ID> = []
        while let id = session.activeID {
            #expect(!thrownRight.contains(id))
            let rating = try #require(ratings[id]?[shown[id, default: 0]])
            shown[id, default: 0] += 1
            if session.rate(rating) == .reviewed { thrownRight.insert(id) }
        }
        #expect(shown == ratings.mapValues(\.count))
        #expect(thrownRight == Set(ids))
    }

    @Test func undoingBringsTheCardBackToBeRatedAgain() {
        let session = StudySession(cards: ids)
        #expect(!session.canUndo(ids[0]))
        session.rate(.easy)
        session.rate(.again)
        // The first was rated a while ago, and another card is up.
        #expect(session.activeID == ids[2])
        session.undo(ids[0])
        #expect(session.activeID == ids[0])
        #expect(session.isFlipped)
        #expect(session.queue == [ids[0], ids[2], ids[1]])
        #expect(session.reviewed.isEmpty)
        #expect(!session.canUndo(ids[0]))
        #expect(session.canUndo(ids[1]))
        session.rate(.good)
        #expect(session.activeID == ids[2])
        #expect(session.reviewed == [ids[0]])
    }

    @Test func undoingTheLastCardReopensTheSession() {
        let session = StudySession(cards: [ids[0]])
        session.rate(.good)
        #expect(session.isComplete)
        session.undo(ids[0])
        #expect(session.activeID == ids[0])
        #expect(session.queue == [ids[0]])
    }

    @Test func undoingHardForgetsItWasGiven() {
        let session = StudySession(cards: [ids[0]])
        session.rate(.hard)
        session.undo(ids[0])
        #expect(session.rate(.hard) == .requeued)
        #expect(session.rate(.hard) == .reviewed)
        // Only the second is taken back.
        session.undo(ids[0])
        #expect(session.rate(.hard) == .reviewed)
    }

    @Test func eachUndoTakesBackOneRating() {
        let store = LibraryStore(fileURL: nil)
        let id = store.dueCards[0].id
        let session = StudySession(cards: store.dueCards.map(\.id))
        var schedules: [Card.Schedule?] = []
        for _ in 1...4 {
            schedules.append(store.card(id)?.schedule)
            session.select(id)
            session.rate(.again)
            store.recordReview(of: id, rating: .again, comesBack: true)
        }
        // Back to the third Again, then the second, the first, and none.
        for left in (0..<4).reversed() {
            #expect(session.canUndo(id))
            session.undo(id)
            store.undoReview(of: id)
            #expect(store.card(id)?.reviews.count == left)
            #expect(store.card(id)?.schedule == schedules[left])
            #expect(session.activeID == id && session.isFlipped)
        }
        #expect(!session.canUndo(id))
    }

    @Test func undoingARevisitLeavesTheCardReviewed() {
        let session = StudySession(cards: ids)
        session.rate(.good)
        session.select(ids[0])
        session.rate(.again)
        session.undo(ids[0])
        #expect(session.reviewed == [ids[0]])
        #expect(session.queue == [ids[1], ids[2]])
        #expect(session.activeID == ids[0])
        session.undo(ids[0])
        #expect(session.reviewed.isEmpty)
        #expect(session.queue == ids)
    }

    @Test func nothingIsLeftToUndoAfterARestartOrADeletion() {
        let session = StudySession(cards: ids)
        session.rate(.good)
        session.rate(.good)
        session.delete(ids[0])
        #expect(!session.canUndo(ids[0]))
        session.restart()
        #expect(!session.canUndo(ids[1]))
        session.undo(ids[1])
        #expect(session.queue == [ids[1], ids[2]])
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

    @Test func arrangingTheQueueDecidesWhatComesNext() {
        let session = StudySession(cards: ids)
        session.arrange([ids[2], ids[0], ids[1]], moving: ids[2])
        #expect(session.queue == [ids[2], ids[0], ids[1]])
        #expect(session.activeID == ids[0])
        session.rate(.good)
        #expect(session.activeID == ids[2])
        // An order for some other queue is ignored.
        session.arrange(ids, moving: ids[0])
        #expect(session.queue == [ids[2], ids[1]])
        session.restart()
        #expect(session.queue == [ids[2], ids[0], ids[1]])
    }

    @Test func aRestartUndoesWhatRatingDidToTheOrderButNotAMove() {
        let session = StudySession(cards: ids)
        session.rate(.again)
        #expect(session.queue == [ids[1], ids[2], ids[0]])
        session.arrange([ids[2], ids[1], ids[0]], moving: ids[2])
        session.restart()
        #expect(session.queue == [ids[0], ids[2], ids[1]])
    }

    @Test func aHeldCardGoesToTheNearestPlace() {
        // Three rows of 78 with 8 between them.
        let slots = QueueSlots(frame: CGRect(x: 20, y: 100, width: 248, height: 250), count: 3)
        #expect(slots.frame(at: 1) == CGRect(x: 20, y: 186, width: 248, height: 78))
        #expect(slots.move(ids[0], toTop: 140, in: ids) == ids)
        #expect(slots.move(ids[0], toTop: 150, in: ids) == [ids[1], ids[0], ids[2]])
        #expect(slots.move(ids[0], toTop: 900, in: ids) == [ids[1], ids[2], ids[0]])
        #expect(slots.move(ids[2], toTop: -50, in: ids) == [ids[2], ids[0], ids[1]])
        #expect(slots.move(UUID(), toTop: 150, in: ids) == ids)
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
