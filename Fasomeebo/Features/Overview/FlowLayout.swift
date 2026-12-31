import Foundation

/// Where the bars and ribbons of a flow go. One scale for the whole drawing: twice the money is twice as thick.
struct FlowLayout {
    struct Bar {
        var column: Int
        var rect: CGRect
        var midY: CGFloat { rect.midY }
    }

    struct Ribbon {
        var link: Flow.Link
        var height: CGFloat
        /// Its top edge, from bar to bar, with two points for each column it passes.
        var top: [CGPoint] = []
    }

    enum Section: CaseIterable { case investments, support, passedOn, outside }

    struct Heading {
        var section: Section
        var y: CGFloat
        var amountXOF: Int64
    }

    static let barWidth: CGFloat = 12

    let width: CGFloat
    let height: CGFloat
    /// Names and amounts of the first columns are on two lines.
    let isStacked: Bool
    /// Points per franc.
    let scale: CGFloat
    /// The left edge of columns 0 to 3: start, people, people after them, end.
    let columnX: [CGFloat]
    /// The columns in use.
    let columns: [Int]
    private(set) var bars: [Flow.Node: Bar] = [:]
    private(set) var ribbons: [Ribbon] = []
    private(set) var headings: [Heading] = []

    /// The room to the right of a column, for the name and amount above its bars.
    func labelWidth(_ column: Int) -> CGFloat {
        let next = columns.first { $0 > column } ?? 3
        return max(columnX[next] - columnX[column] - 6, 0)
    }

    /// `isStacked` puts the names and amounts of the first columns on two lines, `isNarrow` all of them.
    init(_ flow: Flow, width: CGFloat, isNarrow: Bool, isStacked: Bool) {
        self.isStacked = isNarrow || isStacked
        let labelHeight: CGFloat = isNarrow || isStacked ? 33 : 19, rowHeight: CGFloat = isNarrow ? 32 : 19
        let headingHeight: CGFloat = isNarrow ? 38 : 24, padding: CGFloat = 4, laneGap: CGFloat = 5
        let barWidth = Self.barWidth

        func value(_ node: Flow.Node) -> CGFloat { CGFloat(max(flow.inXOF(node), flow.outXOF(node))) }
        var nodes: [Flow.Node] = []
        for node in flow.links.flatMap({ [$0.source, $0.target] }) where !nodes.contains(node) { nodes.append(node) }
        let values = Dictionary(uniqueKeysWithValues: nodes.map { ($0, value($0)) })
        let hasSecond = nodes.contains { Self.column($0, flow) == 2 }

        let last = max(width - (isNarrow ? 168 : 268), 0)
        let x = hasSecond ? [0, last * (isNarrow ? 0.36 : 0.335), last * (isNarrow ? 0.69 : 0.67), last] : [0, last / 2, last / 2, last]
        columnX = x

        // Largest first; the groups of small ones close their column.
        func ordered(_ column: Int) -> [Flow.Node] {
            nodes.enumerated().filter { Self.column($0.element, flow) == column }
                .sorted { lhs, rhs in
                    let l = Self.rank(lhs.element), r = Self.rank(rhs.element)
                    if l != r { return l < r }
                    let lv = values[lhs.element]!, rv = values[rhs.element]!
                    return lv != rv ? lv > rv : lhs.offset < rhs.offset
                }
                .map(\.element)
        }
        let start = ordered(0), first = ordered(1), second = ordered(2), unsorted = ordered(3)
        let sections = Section.allCases.map { section in (section, unsorted.filter { Self.section($0) == section }) }.filter { !$0.1.isEmpty }
        let end = sections.flatMap(\.1)
        let columns = [0] + (first.isEmpty && !hasSecond ? [] : [1]) + (hasSecond ? [2] : []) + [3]
        self.columns = columns

        /// Ribbons that pass a column without stopping.
        func lanes(_ column: Int) -> [Int] {
            flow.links.indices.filter {
                Self.column(flow.links[$0].source, flow) < column && Self.column(flow.links[$0].target, flow) > column
            }
        }
        let amounts = flow.links.map { CGFloat($0.amountXOF) }

        // 1. The scale: the largest at which every column fits, once the room for the names is kept.
        let left = [(start, [Int]()), (first, lanes(1)), (second, lanes(2))].filter { !$0.0.isEmpty || !$0.1.isEmpty }
        let fixed = left.map { CGFloat($0.0.count) * labelHeight + CGFloat($0.1.count) * laneGap }
        let fixedEnd = CGFloat(sections.count) * headingHeight + CGFloat(end.count) * (rowHeight + padding)
        // Many names make the drawing taller, not illegible.
        let height = max(isNarrow ? 450 : 380, (fixed + [fixedEnd]).max()! + 160)
        self.height = height
        var scale = CGFloat.infinity
        for (column, fixed) in zip(left, fixed) {
            let total = column.0.reduce(0) { $0 + values[$1]! } + column.1.reduce(0) { $0 + amounts[$1] }
            scale = min(scale, (height - fixed) / total)
        }
        var small: Set<Flow.Node> = []
        while true {
            let large = end.filter { !small.contains($0) }
            let room = height - CGFloat(sections.count) * headingHeight - CGFloat(small.count) * rowHeight - CGFloat(large.count) * padding
            let fitting = room / large.reduce(0) { $0 + values[$1]! }
            let tooSmall = large.filter { fitting * values[$0]! + padding < rowHeight }
            if tooSmall.isEmpty || tooSmall.count == large.count {
                scale = min(scale, fitting)
                break
            }
            small.formUnion(tooSmall)
        }
        self.scale = scale

        // 2. The columns whose order is fixed: end, start, then people.
        var bars: [Flow.Node: Bar] = [:]
        var lane: [Int: [Int: CGFloat]] = [:]
        let rows = Dictionary(uniqueKeysWithValues: end.map { ($0, max(rowHeight, scale * values[$0]! + padding)) })
        let slack = height - CGFloat(sections.count) * headingHeight - rows.values.reduce(0, +)
        let spread = max(0, min(slack / CGFloat(end.count), 12))
        var y = max(0, (slack - spread * CGFloat(end.count)) / 2)
        for (section, members) in sections {
            headings.append(Heading(section: section, y: y, amountXOF: members.reduce(0) { $0 + flow.inXOF($1) }))
            y += headingHeight
            for node in members {
                let row = rows[node]! + spread, bar = scale * values[node]!
                bars[node] = Bar(column: 3, rect: CGRect(x: x[3], y: y + (row - bar) / 2, width: barWidth, height: bar))
                y += row
            }
        }

        enum Item { case bar(Flow.Node), lane(Int) }
        func stack(_ items: [Item], in column: Int) {
            var needed: CGFloat = 0, names: CGFloat = 0
            for item in items {
                switch item {
                case .bar(let node): needed += scale * values[node]! + labelHeight; names += 1
                case .lane(let link): needed += scale * amounts[link] + laneGap
                }
            }
            names = max(names, 1)
            let spread = max(0, min((height - needed) / names, 46))
            var y = max(0, (height - needed - spread * names) / 2)
            for item in items {
                switch item {
                case .bar(let node):
                    y += labelHeight + spread / 2
                    bars[node] = Bar(column: column, rect: CGRect(x: x[column], y: y, width: barWidth, height: scale * values[node]!))
                    y += scale * values[node]! + spread / 2
                case .lane(let link):
                    lane[link, default: [:]][column] = y
                    y += scale * amounts[link] + laneGap
                }
            }
        }
        stack(start.map(Item.bar), in: 0)
        let passing = lanes(1).sorted { end.firstIndex(of: flow.links[$0].target) ?? .max < end.firstIndex(of: flow.links[$1].target) ?? .max }
        func goesToProject(_ link: Int) -> Bool {
            if case .project = flow.links[link].target { true } else { false }
        }
        stack(
            passing.filter(goesToProject).map(Item.lane) + first.map(Item.bar)
                + passing.filter { !goesToProject($0) }.map(Item.lane), in: 1)

        // 3. The second column of people: each item where its two ends pull it, then pushed apart.
        if hasSecond {
            var items: [(item: Item, height: CGFloat, gap: CGFloat, center: CGFloat, y: CGFloat)] = second.map { node in
                var pull: CGFloat = 0, weight: CGFloat = 0
                for (index, link) in flow.links.enumerated() where link.source == node || link.target == node {
                    let other = link.source == node ? bars[link.target]!.midY : lane[index]?[1] ?? bars[link.source]!.midY
                    pull += amounts[index] * other
                    weight += amounts[index]
                }
                return (.bar(node), scale * values[node]!, labelHeight, pull / weight, 0)
            }
            items += lanes(2).map { index in
                let link = flow.links[index]
                let center = ((lane[index]?[1] ?? bars[link.source]!.midY) + bars[link.target]!.midY) / 2
                return (.lane(index), scale * amounts[index], laneGap, center + CGFloat(end.firstIndex(of: link.target)!) / 10_000, 0)
            }
            items.sort { $0.center < $1.center }
            var y: CGFloat = 0
            for index in items.indices {
                items[index].y = max(y + items[index].gap, items[index].center - items[index].height / 2)
                y = items[index].y + items[index].height
            }
            var bottom = height
            for index in items.indices.reversed() {
                items[index].y = min(items[index].y, bottom - items[index].height)
                bottom = items[index].y - items[index].gap
            }
            for item in items {
                switch item.item {
                case .bar(let node): bars[node] = Bar(column: 2, rect: CGRect(x: x[2], y: item.y, width: barWidth, height: item.height))
                case .lane(let link): lane[link, default: [:]][2] = item.y
                }
            }
        }
        self.bars = bars

        // 4. At each bar, ribbons follow the order of the places they come from or go to.
        func next(_ link: Int) -> CGFloat { lane[link]?.min { $0.key < $1.key }?.value ?? bars[flow.links[link].target]!.midY }
        func previous(_ link: Int) -> CGFloat { lane[link]?.max { $0.key < $1.key }?.value ?? bars[flow.links[link].source]!.midY }
        var leaving: [Int: CGFloat] = [:], entering: [Int: CGFloat] = [:]
        for node in nodes {
            var y = bars[node]!.rect.minY
            for link in flow.links.indices.filter({ flow.links[$0].source == node }).sorted(by: { next($0) < next($1) }) {
                leaving[link] = y
                y += scale * amounts[link]
            }
            y = bars[node]!.rect.minY
            for link in flow.links.indices.filter({ flow.links[$0].target == node }).sorted(by: { previous($0) < previous($1) }) {
                entering[link] = y
                y += scale * amounts[link]
            }
        }
        ribbons = flow.links.enumerated().map { index, link in
            var top = [CGPoint(x: bars[link.source]!.rect.maxX, y: leaving[index]!)]
            for (column, y) in (lane[index] ?? [:]).sorted(by: { $0.key < $1.key }) {
                top += [CGPoint(x: x[column], y: y), CGPoint(x: x[column] + barWidth, y: y)]
            }
            top.append(CGPoint(x: bars[link.target]!.rect.minX, y: entering[index]!))
            return Ribbon(link: link, height: scale * amounts[index], top: top)
        }
        self.width = width
    }

    private static func column(_ node: Flow.Node, _ flow: Flow) -> Int {
        switch node {
        case .owner, .payer, .from, .opening, .advance, .gain: 0
        case .holder(let party): flow.holders[party]?.isSecond == true ? 2 : 1
        case .project, .to, .held, .returned, .alreadyOwed, .fees, .lost: 3
        }
    }

    private static func section(_ node: Flow.Node) -> Section {
        switch node {
        case .project(_, let isInvestment): isInvestment ? .investments : .support
        case .to: .passedOn
        default: .outside
        }
    }

    /// The order within a column, before the amounts.
    private static func rank(_ node: Flow.Node) -> Int {
        switch node {
        case .owner, .held: 0
        case .payer, .returned: 1
        case .from, .alreadyOwed: 2
        case .opening, .fees: 3
        case .advance, .lost: 4
        case .gain: 5
        case .holder(let party), .project(let party, _), .to(let party): party == .others ? 1 : 0
        }
    }
}
