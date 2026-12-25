import Foundation

/// The decks a new install starts with.
nonisolated enum SampleLibrary {
    static func make(today: Date, tomorrow: Date) -> Library {
        let semester = Folder(title: "Computer Science 1st Semester")
        return Library(
            decks: [
                Deck(title: "Data Structures", painting: .bundled(.alpineDawn), cards: [
                    Card(
                        name: "Hash Table Lookup",
                        question: "What is the average-case time complexity of searching for a key in a well-distributed hash table?",
                        code: "bucket = hash(key) % capacity\nreturn table[bucket].find(key)",
                        hint: "Assume a uniform hash function and a load factor kept below 0.75.",
                        answer: "O(1) constant time",
                        detail: "Computing the hash and indexing into the backing array takes constant time. With low collision chains, probing or bucket traversal stays bounded by a small constant.",
                        note: "Worst case degrades to O(n) only if all keys collide into a single bucket.",
                        mastery: Mastery(level: 2),
                        dueOn: today
                    )
                ]),
                Deck(title: "Algorithms", painting: .bundled(.botanicalCourtyard), cards: [
                    Card(
                        name: "Binary Search Midpoint",
                        question: "Why does computing mid = left + (right - left) / 2 prevent integer overflow?",
                        code: "int mid = left + (right - left) / 2;\nif (nums[mid] == target) return mid;",
                        hint: "Consider 32-bit signed integers when left and right are both near INT_MAX.",
                        answer: "Avoids (left + right) overflow",
                        detail: "Adding left + right directly can exceed the maximum 32-bit integer before division by 2. Subtracting left from right first keeps the intermediate difference within bounds.",
                        note: "This classic bug persisted in standard library implementations for over a decade.",
                        dueOn: today
                    )
                ]),
                Deck(title: "Networking", painting: .bundled(.coastalCliffs), cards: [
                    Card(
                        name: "TCP 3-Way Handshake",
                        question: "Which three control packets establish a reliable TCP connection between client and server?",
                        code: "Client  ── SYN ──▶  Server\nClient  ◀─ SYN-ACK ─ Server\nClient  ── ACK ──▶  Server",
                        hint: "Both peers must synchronize initial sequence numbers before sending payload bytes.",
                        answer: "SYN, SYN-ACK, ACK",
                        detail: "The client sends SYN with its initial sequence number, the server replies with SYN-ACK acknowledging it and offering its own sequence number, and the client confirms with ACK.",
                        note: "Once ACK is sent, the client enters the ESTABLISHED state and can stream data.",
                        mastery: Mastery(level: 5),
                        dueOn: today
                    )
                ]),
                Deck(title: "Databases", painting: .bundled(.autumnArchway), cards: [
                    Card(
                        name: "B-Tree vs Hash Index",
                        question: "When should a database table use a B-Tree index instead of a Hash index?",
                        code: "SELECT * FROM events\nWHERE created_at BETWEEN $1 AND $2;",
                        hint: "Think about how keys are ordered in memory and on disk pages.",
                        answer: "For range & sorted queries",
                        detail: "B-Trees keep keys in sorted order, making BETWEEN, >, <, and ORDER BY scans fast across contiguous leaf pages. Hash indexes only support exact equality (=) lookups.",
                        note: "PostgreSQL defaults to B-Tree for almost all general-purpose indexes.",
                        mastery: Mastery(level: 7),
                        dueOn: today
                    )
                ]),
                Deck(title: "Logic", painting: .bundled(.alpineDawn), folderID: semester.id, cards: [
                    Card(
                        name: "Logic",
                        question: "When is the implication P → Q false?",
                        answer: "Only when P is true and Q is false",
                        detail: "An implication with a false premise is vacuously true, so the one failing case is a true premise that leads to a false conclusion.",
                        dueOn: tomorrow
                    )
                ])
            ],
            folders: [semester]
        )
    }
}
