import Foundation

/// What a card's prerequisites never list, as the user asked: GCSE below grade 7 difficulty.
///
/// Maths goes by Pearson Edexcel's specification (1MA1, issue 2): what's in the Foundation tier is known, and what's only in
/// the Higher tier, which it prints in bold, isn't. Computer science has the topics of OCR's (J277, version 3.1). That has
/// no tiers, and Ofqual gives every grade the same topics at another depth, so where grade 7 starts is this app's own
/// judgement, after the user's example of binary search.
nonisolated enum AssumedKnowledge {
    /// For the tutor, which has it in every chat and rarely needs it.
    static let summary = """
    Leave out what the learner knows from school: OCR GCSE Computer Science (J277) below grade 7 difficulty, and everything in the Foundation tier of \
    Edexcel GCSE Maths. Keep grade 7 to 9 computer science, Higher-only maths, and anything beyond GCSE.
    """

    /// For Gemini as it works out a list.
    static let checklist = """
    # KNOWN: never list these, or anything easier

    \(knownComputing)

    \(knownMaths)

    # NOT ASSUMED: list these when the card needs them

    \(keptComputing)

    \(keptMaths)

    Anything beyond GCSE: list it, such as big O notation, recursion, pointers, two's complement, INT_MAX and proof by induction.

    If the card needs a KNOWN topic only in the deeper way under NOT ASSUMED, name that deeper idea and not the topic. If something is on neither list, \
    leave it out if a GCSE student at grade 6 would know it, and list it otherwise.
    """

    static let knownComputing = """
    Computer science (OCR J277, below grade 7):
    - Programming: variables, constants, assignment, input and output; integer, real, Boolean, character and string types, and casting; \
    + - * / ^ MOD DIV; == != < <= > >=; AND, OR and NOT; if, else and switch; for and while loops; random numbers
    - Strings: joining, slicing, length and changing case
    - 1D arrays and lists, writing one with [ ], indexing, and adding an item to the end; what a 2D array and a record are
    - Functions and procedures: parameters, return, and local and global variables
    - Opening, reading, writing and closing files; SQL with SELECT, FROM and WHERE
    - Abstraction, decomposition, flowcharts, pseudocode, and simple trace tables
    - The idea and steps of linear search, binary search (halving a sorted list), bubble sort, merge sort and insertion sort, on a small list
    - Input validation, authentication, comments, indentation, test data, and syntax and logic errors
    - AND, OR and NOT gates, and truth tables with two inputs
    - Binary, denary and hexadecimal up to 8 bits, adding in binary, overflow of 8 bits, and binary shifts
    - Bits, bytes and larger units; ASCII and Unicode; pixels, colour depth and resolution; sample rate and bit depth; file sizes; lossy and lossless compression
    - The CPU, ALU, control unit, cache, registers and the fetch-execute cycle; clock speed and cores; embedded systems
    - RAM, ROM, virtual memory, and optical, magnetic and solid state storage
    - LANs, WANs, client-server and peer-to-peer, routers, switches, star and mesh, DNS, the cloud, Ethernet and Wi-Fi, IP and MAC addresses
    - What a protocol is, and what TCP/IP, HTTP, HTTPS, FTP, POP, IMAP and SMTP are for
    - Malware, phishing, brute force, denial of service, SQL injection as an idea, firewalls, penetration testing and encryption as an idea
    - What an operating system and utility software do; high- and low-level languages, compilers, interpreters and IDEs
    - The Data Protection, Computer Misuse and Copyright acts, and software licences
    """

    static let knownMaths = """
    Maths (Edexcel 1MA1, the whole Foundation tier):
    - Number: the four operations on integers, decimals and fractions; order of operations; primes, factors, multiples, HCF and LCM; \
    integer powers and roots, with the signs for them such as √; standard form; rounding, estimation and error intervals; listing outcomes in order
    - Algebra: substituting, collecting like terms, expanding two brackets, factorising x² + bx + c, laws of indices, rearranging formulae; \
    an expression as a function with an input and output; linear equations and inequalities in one variable, quadratics by factorising, \
    and linear simultaneous equations
    - Graphs: coordinates, y = mx + c, gradients and intercepts, parallel lines, and the shapes of quadratic, cubic and 1/x graphs
    - Sequences: linear nth term, and square, cube, triangular, Fibonacci, arithmetic and simple geometric sequences
    - Ratio and proportion, percentages, percentage change, simple and compound interest, growth and decay, speed and density
    - Geometry: angle facts, polygons, parallel lines, congruence, similar lengths, transformations, constructions, bearings, area, perimeter, volume, \
    circles, arcs and sectors, Pythagoras, sin, cos and tan in right-angled triangles, and adding and scaling vectors
    - Probability: the 0 to 1 scale, relative frequency, Venn diagrams, sample spaces, tree diagrams, and independent and dependent events
    - Statistics: mean, median, mode, range, outliers, bar and pie charts, scatter graphs, correlation, and sampling
    """

    static let keptComputing = """
    Computer science at grade 7 to 9:
    - Searching and sorting as code: how low, high and mid change in a binary search, completing missing lines, and off-by-one errors
    - Tracing a whole search, sort, nested loop or function call with a trace table
    - Nested loops over a 2D array, and passing arrays to functions and returning them
    - Writing or refining a whole algorithm for a larger problem, and comparing two algorithms for a given situation
    - Turning a written condition into a logic circuit, and circuits or truth tables with three or more inputs
    - What the MAR, MDR, program counter and accumulator each hold during the fetch-execute cycle
    - Why protocols are split into layers
    - Why bits lost in a binary shift make it inexact
    """

    static let keptMaths = """
    Maths that's only in the Higher tier:
    - Number: the product rule for counting, fractional indices, estimating powers and roots, surds and rationalising, recurring decimals as fractions, \
    and upper and lower bounds
    - Algebra: algebraic fractions, expanding three brackets, factorising ax² + bx + c, completing the square, the quadratic formula, algebraic proof, \
    inverse and composite functions with f(x) notation, linear and quadratic simultaneous equations, quadratic inequalities, inequalities in two variables, \
    set notation, and iteration
    - Graphs: perpendicular lines, exponential and trigonometric graphs, translating and reflecting graphs, the gradient of a curve, the area under a graph, \
    and the equation of a circle and its tangent
    - Sequences: quadratic nth term, and geometric sequences with surds
    - Rates: constructing proportion equations, average and instantaneous rates of change, and general iterative processes
    - Geometry: circle theorems, the sine and cosine rules, ½ab sin C, trigonometry and Pythagoras in 3D, similar areas and volumes, negative scale factors, \
    combined transformations, and vector proofs
    - Probability: conditional probability
    - Statistics: histograms, cumulative frequency, box plots, quartiles and interquartile range
    """
}
