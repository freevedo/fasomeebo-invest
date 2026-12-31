import Foundation

/// The route of the money, for one filter: from the owner, through the people who hold it, to the projects.
///
/// Each person balances: opening balance + received + owed at the end
/// = spent + passed on (fees and losses included) + still held + already owed at the start.
/// Money only goes forward. A transfer that would go back is an exit, and an entry if it reaches a person.
struct Flow {
    /// A person or a project, or the smallest ones together.
    enum Party: Hashable {
        /// Nil when the entry does not say.
        case one(UUID?)
        case others
    }

    enum Node: Hashable {
        // Where the money starts.
        case owner
        /// Someone whose own balance is not shown.
        case payer(Party)
        case from(Party)
        case opening
        /// Spent by people beyond what they held: the owner owes it.
        case advance
        /// More arrived than was sent.
        case gain
        // On the way.
        case holder(Party)
        // Where it ends.
        case project(Party, isInvestment: Bool)
        case to(Party)
        case held
        case returned
        /// Owed before the period, and paid back by what the person received since.
        case alreadyOwed
        case fees
        case lost
    }

    struct Link: Equatable {
        var source: Node
        var target: Node
        var amountXOF: Int64
    }

    struct Holder: Equatable {
        /// Someone who receives more from other holders than they give them comes second.
        var isSecond = false
        var openingXOF: Int64 = 0
        /// During the period only.
        var moved = PersonBalance()

        var closingXOF: Int64 { openingXOF + moved.heldXOF }
    }

    private(set) var links: [Link] = []
    private(set) var holders: [Party: Holder] = [:]
    /// Amount and fee are converted from euros together for a balance, but apart here: 1 F may be missing or in excess.
    private(set) var rounding: [Node: Int64] = [:]
    /// People the owner owes at the end, and owed at the start.
    private(set) var owedAtEnd: [UUID] = []
    private(set) var owedAtStart: [UUID] = []
    /// When the owner is chosen: what came back, which has no place on their way out.
    private(set) var returnedXOF: Int64 = 0
    private(set) var returnedBy: [UUID?] = []
    /// How many people or projects stand behind `Party.others`.
    private(set) var otherHolders = 0
    private(set) var otherInvestments = 0
    private(set) var otherSupport = 0

    var isEmpty: Bool { links.isEmpty }

    /// `spending` holds the expenses kept by the filter. Without `isGrouped`, everyone keeps their name.
    init(
        transfers: [TransferEntry], expenses: [ExpenseEntry], spending: [ExpenseEntry], ownerID: UUID,
        filter: EntryFilter, days: ClosedRange<Day>, isGrouped: Bool = true
    ) {
        let person = filter.personID
        let sent = transfers
            .filter { days.contains($0.day) && (person == nil || $0.senderID == person || $0.recipientID == person) }
            .sorted { ($0.day, $0.id.uuidString) < ($1.day, $1.id.uuidString) }
        // Balances alone are not a movement.
        guard !spending.isEmpty || (filter.projectID == nil && !sent.isEmpty) else { return }

        var projects: [Bool: Set<UUID?>] = [:]
        for isInvestment in [true, false] {
            let shares = Overview.shares(spending.filter { $0.isInvestment == isInvestment }, by: \.projectID)
            projects[isInvestment] = Self.named(shares.map(\.key), limit: isGrouped ? (isInvestment ? 6 : 2) : .max)
            let others = shares.count - projects[isInvestment]!.count
            if isInvestment { otherInvestments = others } else { otherSupport = others }
        }
        func project(_ expense: ExpenseEntry) -> Node {
            let isNamed = projects[expense.isInvestment]!.contains(expense.projectID)
            return .project(isNamed ? .one(expense.projectID) : .others, isInvestment: expense.isInvestment)
        }

        // A transfer has no project, so only the payers are known.
        if filter.projectID != nil {
            for expense in spending {
                add(expense.payerID == ownerID ? .owner : .payer(.one(expense.payerID)), project(expense), expense.amountXOF)
            }
            return
        }

        func balances(_ isKept: (Day) -> Bool) -> [UUID: PersonBalance] {
            Balances.byPerson(
                transfers: transfers.filter { isKept($0.day) }, expenses: expenses.filter { isKept($0.day) }, ownerID: ownerID)
        }
        let opening = balances { $0 < days.lowerBound }.mapValues(\.heldXOF)
        let moved = balances(days.contains)
        var people: [(id: UUID, holder: Holder, through: Int64)] = []
        for id in Set(opening.keys).union(moved.keys) where person == nil || person == id {
            let holder = Holder(openingXOF: opening[id] ?? 0, moved: moved[id] ?? PersonBalance())
            guard holder.openingXOF != 0 || holder.moved != PersonBalance() else { continue }
            people.append((id, holder, max(holder.openingXOF, 0) + holder.moved.receivedXOF + max(-holder.closingXOF, 0)))
        }
        people.sort { ($1.through, $0.id.uuidString) < ($0.through, $1.id.uuidString) }
        let namedPeople = Self.named(people.map(\.id), limit: isGrouped ? 6 : .max)
        otherHolders = people.count - namedPeople.count

        /// The bar of a person, or nil for the owner and for anyone who has none.
        func holder(_ id: UUID?) -> Party? {
            guard let id, id != ownerID, person == nil || person == id else { return nil }
            return namedPeople.contains(id) ? .one(id) : .others
        }
        for (id, one, _) in people {
            let party = holder(id)!
            holders[party, default: Holder()].openingXOF += one.openingXOF
            holders[party]!.moved.receivedXOF += one.moved.receivedXOF
            holders[party]!.moved.passedOnXOF += one.moved.passedOnXOF
            holders[party]!.moved.spentXOF += one.moved.spentXOF
        }
        var given: [Party: Int64] = [:]
        for transfer in sent {
            guard let sender = holder(transfer.senderID), let recipient = holder(transfer.recipientID), sender != recipient else { continue }
            given[sender, default: 0] += transfer.paidXOF
            given[recipient, default: 0] -= transfer.receivedXOF
        }
        for (party, amount) in given where amount < 0 { holders[party]?.isSecond = true }

        for transfer in sent {
            let isFromOwner = transfer.senderID == ownerID, isToOwner = transfer.recipientID == ownerID
            let sender = holder(transfer.senderID), recipient = holder(transfer.recipientID)
            let amount = transfer.amount.inXOF
            let arrived = min(amount, transfer.receivedXOF), gain = max(transfer.receivedXOF - amount, 0)
            let source: Node = isFromOwner ? .owner : sender.map(Node.holder) ?? .payer(.one(transfer.senderID))

            if person == nil || person == transfer.senderID {
                let fee = Balances.fees([transfer])
                add(source, .fees, fee)
                add(source, .lost, amount - arrived)
                let rest = transfer.paidXOF - fee - amount
                if rest != 0 { rounding[source, default: 0] += rest }
            }
            if let recipient { add(.gain, .holder(recipient), gain) }
            if transfer.senderID == transfer.recipientID || (sender != nil && sender == recipient) { continue }

            if isToOwner {
                if person == ownerID {
                    returnedXOF += transfer.receivedXOF
                    if !returnedBy.contains(transfer.senderID) { returnedBy.append(transfer.senderID) }
                } else {
                    add(source, .returned, arrived)
                    add(.gain, .returned, gain)
                }
            } else if let recipient, sender.map({ !holders[$0]!.isSecond && holders[recipient]!.isSecond }) ?? (isFromOwner || person == nil) {
                add(source, .holder(recipient), arrived)
            } else {
                // Backwards, sideways, or to or from someone who is not shown.
                if person == nil || person == transfer.senderID { add(source, .to(recipient ?? .one(transfer.recipientID)), arrived) }
                if let recipient { add(.from(sender ?? .one(transfer.senderID)), .holder(recipient), arrived) }
            }
        }
        for expense in spending {
            let payer = expense.payerID == ownerID ? Node.owner : holder(expense.payerID).map(Node.holder) ?? .payer(.one(expense.payerID))
            add(payer, project(expense), expense.amountXOF)
        }
        for (id, one, _) in people {
            let node = Node.holder(holder(id)!)
            add(.opening, node, one.openingXOF)
            add(node, .alreadyOwed, -one.openingXOF)
            add(node, .held, one.closingXOF)
            add(.advance, node, -one.closingXOF)
            if one.openingXOF < 0 { owedAtStart.append(id) }
            if one.closingXOF < 0 { owedAtEnd.append(id) }
        }
    }

    func outXOF(_ node: Node) -> Int64 { links.reduce(0) { $1.source == node ? $0 + $1.amountXOF : $0 } }
    func inXOF(_ node: Node) -> Int64 { links.reduce(0) { $1.target == node ? $0 + $1.amountXOF : $0 } }

    /// Each place money leaves, largest amount first: the start, then people.
    var bySource: [(source: Node, links: [Link])] {
        func rank(_ node: Node) -> Int {
            switch node {
            case .owner: 0
            case .holder(let party): holders[party]?.isSecond == true ? 3 : 2
            default: 1
            }
        }
        return Dictionary(grouping: links, by: \.source)
            .map { (source: $0, links: $1.sorted { $0.amountXOF > $1.amountXOF }, first: links.firstIndex(of: $1[0])!) }
            .sorted { (rank($0.source), -totalXOF($0.source), $0.first) < (rank($1.source), -totalXOF($1.source), $1.first) }
            .map { ($0.source, $0.links) }
    }

    /// What went through, rounding included.
    func totalXOF(_ node: Node) -> Int64 {
        let received = inXOF(node)
        return received > 0 ? received : outXOF(node) + (rounding[node] ?? 0)
    }

    private mutating func add(_ source: Node, _ target: Node, _ amount: Int64) {
        guard amount > 0 else { return }
        if let index = links.firstIndex(where: { $0.source == source && $0.target == target }) {
            links[index].amountXOF += amount
        } else {
            links.append(Link(source: source, target: target, amountXOF: amount))
        }
    }

    /// The first ones, largest first. Never leaves a single one out.
    private static func named<ID: Hashable>(_ sorted: [ID], limit: Int) -> Set<ID> {
        Set(sorted.count - 1 <= limit ? sorted[...] : sorted.prefix(limit))
    }
}
