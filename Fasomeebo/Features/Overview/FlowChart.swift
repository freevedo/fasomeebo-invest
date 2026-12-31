import AppKit
import SwiftUI

/// What the parts of a flow are called, and their colours.
struct FlowNames {
    let flow: Flow
    let people: [Person]
    let projects: [Project]
    let filter: EntryFilter
    let days: ClosedRange<Day>
    let colors: ProjectColors

    var owner: String { people.first { $0.role == .owner }?.name ?? "" }
    private var isOwnerChosen: Bool { people.first { $0.id == filter.personID }?.role == .owner }
    private var dayBefore: String { shortDate(Day(days.lowerBound.date.addingTimeInterval(-86_400))) }

    func name(_ node: Flow.Node) -> String {
        switch node {
        case .owner: owner
        case .payer(let party), .holder(let party): person(party)
        case .from(let party): String(localized: "Reçu de \(person(party))")
        case .opening: String(localized: "Solde au \(dayBefore)")
        case .advance:
            flow.owedAtEnd.count == 1
                ? String(localized: "Avancé, dû à \(person(flow.owedAtEnd[0]))")
                : String(localized: "Avancé, dû à \(flow.owedAtEnd.count) personnes")
        case .gain: String(localized: "Gain de transfert")
        case .project(.one(let id), _): project(id)
        case .project(.others, let isInvestment):
            isInvestment
                ? String(localized: "Autres projets (\(flow.otherInvestments))")
                : String(localized: "Autres soutiens (\(flow.otherSupport))")
        case .to(let party):
            isOwnerChosen ? String(localized: "Envoyé à \(person(party))") : String(localized: "Remis à \(person(party))")
        case .held: String(localized: "Encore détenu")
        case .returned: String(localized: "Rendu à \(owner)")
        case .alreadyOwed: String(localized: "Déjà dû au \(dayBefore)")
        case .fees: String(localized: "Frais payés")
        case .lost: String(localized: "Perdu en route")
        }
    }

    func person(_ id: UUID?) -> String { people.first { $0.id == id }?.name ?? String(localized: "Non renseigné") }

    private func person(_ party: Flow.Party) -> String {
        switch party {
        case .one(let id): person(id)
        case .others: String(localized: "Autres personnes (\(flow.otherHolders))")
        }
    }

    private func project(_ id: UUID?) -> String {
        projects.first { $0.id == id }?.name ?? String(localized: "Non renseigné")
    }

    func color(_ node: Flow.Node) -> Color {
        switch node {
        case .project(.one(let id), true): colors.color(id)
        case .project: ProjectColors.grey
        default: ProjectColors.neutral
        }
    }

    func isSupport(_ node: Flow.Node) -> Bool {
        if case .project(_, isInvestment: false) = node { true } else { false }
    }

    func spoken(_ link: Flow.Link, _ style: AmountStyle) -> String {
        let target = isSupport(link.target) ? String(localized: "\(name(link.target)), soutien familial") : name(link.target)
        return String(localized: "\(name(link.source)) vers \(target)\u{00A0}: \(style.spoken(link.amountXOF))")
    }
}

/// The flow as ribbons, drawn from left to right.
struct FlowChart: View {
    let names: FlowNames
    /// Without groups, for VoiceOver.
    let fullNames: FlowNames
    let style: AmountStyle
    let isNarrow: Bool
    @State private var width: CGFloat = 0
    @State private var hovered: Hovered?

    private enum Part: Equatable { case node(Flow.Node), link(Int) }
    private struct Hovered { var part: Part, point: CGPoint }

    private var flow: Flow { names.flow }
    private var isByProject: Bool { names.filter.projectID != nil }

    var body: some View {
        let layout = makeLayout()
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                ForEach(layout.columns, id: \.self) { column in
                    header(column).lineLimit(1)
                        .frame(width: column == 3 ? nil : layout.labelWidth(column), alignment: .leading)
                        .offset(x: layout.columnX[column])
                }
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(.secondary)
            Divider()
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in draw(layout, in: context) }
                headings(layout)
                ForEach(layout.bars.sorted { ($0.value.column, $0.value.rect.minY) < ($1.value.column, $1.value.rect.minY) }, id: \.key) { node, bar in
                    if bar.column == 3 { endLabel(node, bar, layout) } else { label(node, bar, layout) }
                }
            }
            .frame(height: layout.height)
            .contentShape(.rect)
            .onContinuousHover { phase in
                guard case .active(let point) = phase, let part = part(at: point, layout) else { return hovered = nil }
                // The details stay still while the pointer moves along the same part.
                if part != hovered?.part { hovered = Hovered(part: part, point: point) }
            }
            .overlay(alignment: .topLeading) { details(layout) }
        }
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear { width = geometry.size.width }
                    .onChange(of: geometry.size.width) { _, new in width = new }
            }
        }
        .onChange(of: flow.links) { hovered = nil }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chemin de l’argent")
        .accessibilityChildren {
            VStack {
                ForEach(fullNames.flow.links.indices, id: \.self) { index in
                    Text(fullNames.spoken(fullNames.flow.links[index], style))
                }
            }
        }
    }

    private func makeLayout() -> FlowLayout {
        let layout = FlowLayout(flow, width: width, isNarrow: isNarrow, isStacked: false)
        guard !isNarrow, layout.bars.contains(where: { node, bar in
            bar.column < 3 && Self.width(names.name(node), .semibold) + Self.width(amount(node), .regular) + 10 > layout.labelWidth(bar.column)
        }) else { return layout }
        return FlowLayout(flow, width: width, isNarrow: isNarrow, isStacked: true)
    }

    private static func width(_ text: String, _ weight: NSFont.Weight) -> CGFloat {
        let size = NSFont.preferredFont(forTextStyle: .body).pointSize
        return (text as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)]).width
    }

    private func amount(_ node: Flow.Node) -> String { style.text(flow.totalXOF(node)) }

    // MARK: Drawing

    private func draw(_ layout: FlowLayout, in context: GraphicsContext) {
        for (index, ribbon) in layout.ribbons.enumerated() {
            let color = names.color(ribbon.link.target)
            let opacity = !isStrong(index) ? 0.1 : color == ProjectColors.neutral ? 0.25 : 0.5
            context.fill(Self.path(ribbon), with: .color(color.opacity(opacity)))
        }
        for (node, bar) in layout.bars {
            context.fill(Path(bar.rect), with: .color(names.color(node).opacity(isStrong(node) ? 1 : 0.35)))
        }
    }

    /// `margin` widens it, to point at thin ones.
    private static func path(_ ribbon: FlowLayout.Ribbon, margin: CGFloat = 0) -> Path {
        func edge(_ points: [CGPoint], _ path: inout Path) {
            for (from, to) in zip(points, points.dropFirst()) {
                let middle = (from.x + to.x) / 2
                path.addCurve(to: to, control1: CGPoint(x: middle, y: from.y), control2: CGPoint(x: middle, y: to.y))
            }
        }
        let top = ribbon.top.map { CGPoint(x: $0.x, y: $0.y - margin) }
        let bottom = ribbon.top.reversed().map { CGPoint(x: $0.x, y: $0.y + ribbon.height + margin) }
        var path = Path()
        path.move(to: top[0])
        edge(top, &path)
        path.addLine(to: bottom[0])
        edge(bottom, &path)
        path.closeSubpath()
        return path
    }

    // MARK: Text

    private func header(_ column: Int) -> Text {
        switch column {
        case 0: isByProject ? Text("Payé par") : Text("Origine")
        case 1: Text("Personnes")
        case 2: Text("Remis ensuite à")
        default: isByProject ? Text("Projet") : Text("Destination")
        }
    }

    private func headings(_ layout: FlowLayout) -> some View {
        ForEach(layout.headings, id: \.section) { heading in
            let isProjects = heading.section == .investments || heading.section == .support
            pair {
                switch heading.section {
                case .investments: Text("Investissements")
                case .support: Text("Soutien familial, non investi")
                case .passedOn: Text("Transmis")
                case .outside: Text("Hors projets")
                }
            } amount: {
                if isProjects { Text(style.text(heading.amountXOF)) }
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(width: max(layout.width - layout.columnX[3], 0), alignment: .leading)
            .offset(x: layout.columnX[3], y: heading.y + 4)
        }
    }

    /// To the right of a bar of the last column.
    private func endLabel(_ node: Flow.Node, _ bar: FlowLayout.Bar, _ layout: FlowLayout) -> some View {
        let x = bar.rect.maxX + 8
        return pair { Text(names.name(node)).fontWeight(.medium) } amount: { Text(amount(node)) }
            .frame(width: max(layout.width - x, 0), height: 32)
            .offset(x: x, y: bar.midY - 16)
    }

    /// Side by side, or one above the other in a narrow window.
    private func pair(@ViewBuilder name: () -> some View, @ViewBuilder amount: () -> some View) -> some View {
        let stack = isNarrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 8))
        return stack {
            name().frame(maxWidth: .infinity, alignment: .leading)
            amount().monospacedDigit().fixedSize()
        }
        .lineLimit(1)
    }

    /// Above a bar of the other columns, on a backing because ribbons pass behind.
    private func label(_ node: Flow.Node, _ bar: FlowLayout.Bar, _ layout: FlowLayout) -> some View {
        let stack = layout.isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 6))
        return stack {
            Text(names.name(node)).fontWeight(.semibold)
            Text(amount(node)).monospacedDigit().layoutPriority(1)
        }
        .lineLimit(1)
        .padding(.trailing, 4)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.85), in: .rect(cornerRadius: 3))
        .frame(width: layout.labelWidth(bar.column), height: 34, alignment: .bottomLeading)
        .offset(x: bar.rect.minX, y: bar.rect.minY - 35)
    }

    // MARK: Pointer

    private func part(at point: CGPoint, _ layout: FlowLayout) -> Part? {
        if let bar = layout.bars.first(where: { $0.value.rect.insetBy(dx: -4, dy: -3).contains(point) }) { return .node(bar.key) }
        // The thinnest one: it lies over the others.
        return layout.ribbons.enumerated()
            .filter { Self.path($0.element, margin: max(3 - $0.element.height / 2, 0)).contains(point) }
            .min { $0.element.height < $1.element.height }
            .map { .link($0.offset) }
    }

    private func isStrong(_ index: Int) -> Bool {
        switch hovered?.part {
        case nil: true
        case .link(let hovered): hovered == index
        case .node(let node): flow.links[index].source == node || flow.links[index].target == node
        }
    }

    private func isStrong(_ node: Flow.Node) -> Bool {
        hovered.map { $0.part == .node(node) } ?? true
            || flow.links.indices.contains { isStrong($0) && (flow.links[$0].source == node || flow.links[$0].target == node) }
    }

    @ViewBuilder private func details(_ layout: FlowLayout) -> some View {
        if let hovered, let detail = detail(hovered.part) {
            let point = hovered.point, isRight = point.x > layout.width / 2, isLow = point.y > layout.height / 2
            detail
                .frame(width: isRight ? max(point.x - 12, 0) : 0, alignment: isRight ? .trailing : .leading)
                .frame(height: isLow ? max(point.y - 8, 0) : 0, alignment: isLow ? .bottom : .top)
                .offset(x: isRight ? 0 : point.x + 12, y: isLow ? 0 : point.y + 12)
        }
    }

    private func detail(_ part: Part) -> ChartDetail? {
        switch part {
        case .link(let index):
            guard flow.links.indices.contains(index) else { return nil }
            let link = flow.links[index]
            let isExpense = if case .project = link.target { true } else { false }
            return ChartDetail(
                title: "\(names.name(link.source)) → \(names.name(link.target))", lines: [],
                totalLabel: isExpense ? String(localized: "Dépensé") : String(localized: "Montant"), total: style.text(link.amountXOF))
        case .node(.holder(let party)):
            guard let holder = flow.holders[party] else { return nil }
            return .balance(names.name(.holder(party)), opening: holder.openingXOF == 0 ? nil : (names.name(.opening), holder.openingXOF), holder.moved, style)
        case .node(let node):
            let isSource = flow.outXOF(node) > 0
            let links = flow.links.filter { $0.source == node || $0.target == node }.sorted { $0.amountXOF > $1.amountXOF }
            return ChartDetail(
                title: names.name(node),
                lines: links.map { .init(label: names.name(isSource ? $0.target : $0.source), amount: style.text($0.amountXOF)) },
                totalLabel: String(localized: "Total"), total: amount(node))
        }
    }
}

extension ChartDetail {
    /// What a person received, passed on, spent and still holds.
    static func balance(_ name: String, opening: (label: String, amountXOF: Int64)? = nil, _ balance: PersonBalance, _ style: AmountStyle) -> Self {
        let held = (opening?.amountXOF ?? 0) + balance.heldXOF
        return ChartDetail(
            title: name,
            lines: (opening.map { [.init(label: $0.label, amount: style.text($0.amountXOF))] } ?? []) + [
                .init(label: String(localized: "Reçu"), amount: style.text(balance.receivedXOF)),
                .init(label: String(localized: "Transmis, frais compris"), amount: style.text(balance.passedOnXOF)),
                .init(label: String(localized: "Dépensé"), amount: style.text(balance.spentXOF)),
            ],
            totalLabel: held < 0 ? String(localized: "Vous lui devez") : String(localized: "Détient"),
            total: style.text(abs(held)))
    }
}

/// The same flow as text, with every name.
struct FlowList: View {
    let names: FlowNames
    let style: AmountStyle
    let isWide: Bool

    var body: some View {
        let groups = names.flow.bySource
        let half = groups.reduce(0) { $0 + $1.links.count + 2 } / 2
        var rows = 0
        let split = groups.firstIndex { rows += $0.links.count + 2; return rows >= half }.map { $0 + 1 } ?? 0
        if isWide {
            HStack(alignment: .top, spacing: 40) {
                column(groups[..<split])
                column(groups[split...])
            }
        } else {
            column(groups[...])
        }
    }

    private func column(_ groups: ArraySlice<(source: Flow.Node, links: [Flow.Link])>) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(groups, id: \.source) { source, links in
                VStack(spacing: 8) {
                    row(Text(names.name(source)), names.flow.totalXOF(source)).fontWeight(.semibold)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                    Divider()
                    ForEach(links, id: \.target) { link in
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                            row(Text(names.name(link.target)), link.amountXOF, note: names.isSupport(link.target))
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(names.spoken(link, style))
                    }
                    if let rounding = names.flow.rounding[source], rounding != 0 {
                        row(Text("Arrondi de la conversion"), rounding).foregroundStyle(.secondary)
                            .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func row(_ name: Text, _ amount: Int64, note isSupport: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            name
            if isSupport { Text("soutien familial").font(.callout).foregroundStyle(.secondary) }
            Spacer(minLength: 8)
            Text(style.text(amount)).monospacedDigit().fixedSize()
        }
    }
}
