import Foundation

extension Destination {
    var label: String {
        switch self {
        case .overview: String(localized: "Vue d’ensemble")
        case .projects: String(localized: "Projets")
        case .people: String(localized: "Personnes")
        case .journal: String(localized: "Journal")
        }
    }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .projects: "folder"
        case .people: "person.2"
        case .journal: "list.bullet.rectangle"
        }
    }
}

extension PersonRole {
    var label: String {
        switch self {
        case .owner: String(localized: "Propriétaire")
        case .family: String(localized: "Famille")
        case .manager: String(localized: "Gérant")
        case .employee: String(localized: "Employé(e)")
        case .other: String(localized: "Autre")
        }
    }
}

extension ProjectKind {
    var label: String {
        switch self {
        case .land: String(localized: "Terrain")
        case .construction: String(localized: "Construction")
        case .plantation: String(localized: "Plantation")
        case .livestock: String(localized: "Élevage")
        case .business: String(localized: "Entreprise")
        case .savings: String(localized: "Épargne")
        case .other: String(localized: "Autre")
        }
    }

    var symbol: String {
        switch self {
        case .land: "map"
        case .construction: "hammer"
        case .plantation: "leaf"
        case .livestock: "pawprint"
        case .business: "storefront"
        case .savings: "banknote"
        case .other: "tag"
        }
    }
}

extension ProjectStatus {
    var label: String {
        switch self {
        case .planned: String(localized: "Prévu")
        case .active: String(localized: "En cours")
        case .paused: String(localized: "En pause")
        case .done: String(localized: "Terminé")
        }
    }

    var symbol: String {
        switch self {
        case .planned: "calendar"
        case .active: "play.circle"
        case .paused: "pause.circle"
        case .done: "checkmark.circle"
        }
    }
}

extension TransferMethod {
    var label: String {
        switch self {
        case .bankTransfer: String(localized: "Virement bancaire")
        case .mobileMoney: String(localized: "Mobile money")
        case .moneyTransferService: String(localized: "Service de transfert")
        case .cash: String(localized: "Espèces")
        case .other: String(localized: "Autre")
        }
    }
}

extension ExpenseCategory {
    var label: String {
        switch self {
        case .landPurchase: String(localized: "Achat de terrain")
        case .materials: String(localized: "Matériaux")
        case .labour: String(localized: "Main-d’œuvre")
        case .equipment: String(localized: "Équipement")
        case .plantsAndAnimals: String(localized: "Plantes et animaux")
        case .paperwork: String(localized: "Démarches administratives")
        case .transport: String(localized: "Transport")
        case .contribution: String(localized: "Contribution")
        case .other: String(localized: "Autre")
        }
    }
}

/// A stored day in full, such as "12 mars 2025".
func longDate(_ day: Int) -> String {
    Day(rawValue: day)?.date.formatted(date: .long, time: .omitted) ?? String(localized: "Non renseigné")
}
