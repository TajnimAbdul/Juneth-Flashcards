import MCP

/// How the tools are described to Claude.
nonisolated extension LibraryTools {
    static let instructions = """
    Reads and changes the user's flashcards in the Juneth Flashcard app on this Mac. Decks hold cards, and folders hold \
    decks. Everything goes by ID. The app opens in the background if it's closed.

    \(CardFormat.guide)

    Before changing a card, read it, and send its revision with the edit. Anything deleted goes to Recently deleted, \
    where only the user can restore it. Ratings and due dates can't be changed.
    """

    /// What makes a good title, for whichever AI writes it.
    static let titleGuide = """
    2 to 6 words that name what the card is about, like "B-tree vs hash index", and never the question itself or part of it. \
    It shows before the answer does, so it must not give any of that away. Plain text, at most \(longestTitle) letters.
    """

    static let all = [
        Tool(
            name: "list_decks",
            description: "Lists every deck and folder in the user's order, with their IDs, how many cards each deck has and the folder it's in.",
            title: "List decks", annotations: [.readOnly, .closedWorld]
        ),
        Tool(
            name: "read_deck",
            description: "Reads a deck's cards in full, both sides, and how well the user knows each. If there's a next_offset, there are more: call it again with that offset.",
            inputSchema: input(["deck_id": id("deck"), "offset": number("How many cards to skip.", from: 0), "limit": number("The most cards to read. 50 unless it's given.", from: 1, to: 100)], required: ["deck_id"]),
            title: "Read deck", annotations: [.readOnly, .closedWorld]
        ),
        Tool(
            name: "read_card",
            description: "Reads one card in full, with the revision that edit_card needs, how well the user knows it, and its latest ratings.",
            inputSchema: input(["card_id": id("card")], required: ["card_id"]),
            title: "Read card", annotations: [.readOnly, .closedWorld]
        ),
        Tool(
            name: "search_cards",
            description: "Finds the cards with some text in their title or on either side, in every deck or in one. Capitals and accents don't matter.",
            inputSchema: input(["text": ["type": "string", "description": "What to look for."], "deck_id": id("deck", "to look in. Leave it out for all of them")], required: ["text"]),
            title: "Search cards", annotations: [.readOnly, .closedWorld]
        ),
        Tool(
            name: "study_progress",
            description: "Says how studying is going, for the whole library or one deck: mastery, what's due today, new cards held back by the daily limit, and the cards most often rated Again. For the whole library, also the mastery of every deck, the streak and today's study time, so there's no need to ask for each deck.",
            inputSchema: input(["deck_id": id("deck", "to report on. Leave it out for all of them")]),
            title: "Study progress", annotations: [.readOnly, .closedWorld]
        ),
        Tool(
            name: "create_deck",
            description: "Makes an empty deck, in a folder if one is given.",
            inputSchema: input(["title": ["type": "string"], "folder_id": id("folder", "to put it in. Leave it out for the home screen")], required: ["title"]),
            title: "Create deck", annotations: [.nonDestructive, .closedWorld]
        ),
        Tool(
            name: "create_folder",
            description: "Makes an empty folder for decks. A folder can't go in another.",
            inputSchema: input(["title": ["type": "string"]], required: ["title"]),
            title: "Create folder", annotations: [.nonDestructive, .closedWorld]
        ),
        Tool(
            name: "add_cards",
            description: "Adds up to 100 new cards to the end of a deck. Give each a title. If one is wrong, none are added. The user's daily limit on new cards still holds, so a lot of cards won't all come up at once.",
            inputSchema: input([
                "deck_id": id("deck"),
                "cards": [
                    "type": "array", "minItems": 1, "maxItems": 100,
                    "items": [
                        "type": "object", "required": ["front"], "additionalProperties": false,
                        "properties": ["title": ["type": "string", "description": .string("The card's title: \(titleGuide)")], "front": side("The question. It can't be empty."), "back": side("The answer.")]
                    ]
                ]
            ], required: ["deck_id", "cards"]),
            title: "Add cards", annotations: [.nonDestructive, .closedWorld]
        ),
        Tool(
            name: "edit_card",
            description: "Replaces the front of a card, the back or both. Read the card first, and give every block the side should have, not only the changed ones. A side that's left out stays as it is. The user can go back to the old version in the app.",
            inputSchema: input([
                "card_id": id("card"),
                "revision": number("The card's revision when it was read. If it has changed since, the edit is refused.", from: 0),
                "front": side("The whole new question."), "back": side("The whole new answer.")
            ], required: ["card_id", "revision"]),
            title: "Edit card", annotations: [.destructive, .closedWorld]
        ),
        Tool(
            name: "set_titles",
            description: "Gives up to 100 cards their titles, or changes them. Nothing on the cards changes. If one is wrong, none are set. Leave a title that a card already has, unless the user wants another.",
            inputSchema: input([
                "titles": [
                    "type": "array", "minItems": 1, "maxItems": 100,
                    "items": [
                        "type": "object", "required": ["card_id", "title"], "additionalProperties": false,
                        "properties": ["card_id": id("card"), "title": ["type": "string", "description": .string(titleGuide)]]
                    ]
                ]
            ], required: ["titles"]),
            title: "Set titles", annotations: [.nonDestructive, .closedWorld]
        ),
        Tool(
            name: "delete_card",
            description: "Moves a card to Recently deleted.",
            inputSchema: input(["card_id": id("card")], required: ["card_id"]),
            title: "Delete card", annotations: [.destructive, .closedWorld]
        ),
        Tool(
            name: "delete_deck",
            description: "Moves a deck and all of its cards to Recently deleted.",
            inputSchema: input(["deck_id": id("deck")], required: ["deck_id"]),
            title: "Delete deck", annotations: [.destructive, .closedWorld]
        ),
        Tool(
            name: "delete_folder",
            description: "Moves a folder to Recently deleted, along with every deck in it.",
            inputSchema: input(["folder_id": id("folder")], required: ["folder_id"]),
            title: "Delete folder", annotations: [.destructive, .closedWorld]
        )
    ]

    // MARK: Schemas

    private static func input(_ properties: [String: Value], required: [String] = []) -> Value {
        ["type": "object", "properties": .object(properties), "required": .array(required.map(Value.string))]
    }

    private static func id(_ what: String, _ use: String = "") -> Value {
        ["type": "string", "description": .string("The ID of the \(what)\(use.isEmpty ? "" : " \(use)").")]
    }

    private static func number(_ description: String, from least: Int, to most: Int? = nil) -> Value {
        var schema: [String: Value] = ["type": "integer", "description": .string(description), "minimum": .int(least)]
        if let most { schema["maximum"] = .int(most) }
        return .object(schema)
    }

    private static func side(_ description: String) -> Value {
        [
            "type": "array", "description": .string("\(description) A list of blocks, starting with the title."),
            "items": [
                "type": "object", "required": ["kind"], "additionalProperties": false,
                "properties": [
                    "kind": ["type": "string", "enum": .array(Block.Kind.allCases.map { .string($0.rawValue) })],
                    "text": [
                        "description": "A string, or a list of parts with styles or equations. For an equation block, its LaTeX.",
                        "anyOf": [
                            ["type": "string"],
                            ["type": "array", "items": [
                                "type": "object", "additionalProperties": false,
                                "properties": [
                                    "text": ["type": "string"],
                                    "styles": ["type": "array", "items": ["type": "string", "enum": ["bold", "italic", "code"]]],
                                    "equation": ["type": "string", "description": "LaTeX, for an equation inside the line. It goes in place of a text and styles."]
                                ]
                            ]]
                        ]
                    ],
                    "level": ["type": "integer", "minimum": 0, "maximum": 2, "description": "How far a bullet is indented."],
                    "decoration": ["type": "string", "enum": ["focus", "block"]],
                    "weight": ["type": "string", "enum": .array(Block.Weight.allCases.map { .string($0.rawValue) }), "description": "Only for a separator."],
                    "file": ["type": "string", "description": "Only for an image. The file it had when it was read."],
                    "size": ["type": "string", "enum": .array(Picture.Size.allCases.map { .string($0.rawValue) }), "description": "Only for an image."],
                    "url": ["type": "string", "description": "Only for a video. A link to it on YouTube."]
                ]
            ]
        ]
    }
}
