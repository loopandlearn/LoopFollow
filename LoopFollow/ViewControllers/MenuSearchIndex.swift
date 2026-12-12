// LoopFollow
// MenuSearchIndex.swift

import Foundation

/// A single searchable menu entry. `kind` carries how tapping it should behave so results reuse the same
/// navigation as the live rows.
struct MenuSearchItem: Identifiable {
    let title: String
    let icon: String
    let keywords: [String]
    let kind: Kind
    var subtitle: String? = nil

    enum Kind {
        case settings(SettingsRoute)
        case feature(TabItem)
        case remote(RemoteCommandScreen.Entry)
        case alarm(AlarmsContainerView.MenuSearchTarget)
        case viewLog
        case shareLogs
        case link(URL)
    }

    var id: String {
        // Leaf settings share their screen's route, so the title is part of
        // the identity.
        switch kind {
        case let .settings(route): return "settings.\(route).\(title)"
        case let .feature(item): return "feature.\(item.rawValue)"
        case let .remote(entry): return "remote.\(entry.screen.rawValue)"
        case let .alarm(.alarm(id)): return "alarm.\(id.uuidString)"
        case let .alarm(.addAlarm(type)): return "addAlarm.\(type.rawValue)"
        case .viewLog: return "viewLog"
        case .shareLogs: return "shareLogs"
        case let .link(url): return "link.\(url.absoluteString)"
        }
    }

    func matches(_ query: String) -> Bool {
        title.localizedCaseInsensitiveContains(query)
            || keywords.contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

enum MenuSearchIndex {
    /// External Support & Community links, shared by the menu and search so their titles live in one place.
    static let supportLinks: [(title: String, icon: String, url: URL)] = [
        ("LoopFollow Docs", "book", URL(string: "https://loopfollowdocs.org/")!),
        ("Loop and Learn Discord", "bubble.left.and.bubble.right", URL(string: "https://discord.gg/KQgk3gzuYU")!),
        ("LoopFollow Facebook Group", "person.2.fill", URL(string: "https://www.facebook.com/groups/loopfollowlnl")!),
    ]

    /// The searchable universe, assembled from the same sources that render the menu, the Settings screens,
    /// the Remote tab and the alarm list. Screens, features, remote commands and alarms come before the single
    /// settings, so they rank above them.
    static func items(nightscoutConfigured: Bool, remote: RemoteCommandScreen.State, alarms: [Alarm]) -> [MenuSearchItem] {
        var items: [MenuSearchItem] = [
            MenuSearchItem(title: "Settings", icon: "gearshape", keywords: [], kind: .settings(.settings)),
        ]

        let settingsSections = SettingsRoute.menuSections(nightscoutConfigured: nightscoutConfigured)

        for (_, routes) in settingsSections {
            for route in routes {
                items.append(MenuSearchItem(title: route.title, icon: route.icon, keywords: route.keywords, kind: .settings(route)))
            }
        }

        for item in TabItem.featureOrder {
            items.append(MenuSearchItem(title: item.displayName, icon: item.icon, keywords: [], kind: .feature(item)))
        }

        for entry in RemoteCommandScreen.entries(for: remote) where entry.isAvailable {
            items.append(MenuSearchItem(
                title: entry.screen.title,
                icon: entry.screen.icon,
                keywords: entry.screen.keywords,
                kind: .remote(entry),
                subtitle: "Remote"
            ))
        }

        // One hit per configured alarm, and one per alarm type that has none, which opens Add Alarm.
        let alarmKeywords = { (type: AlarmType) in [type.rawValue, type.blurb, "alarm", "alert"] }
        for alarm in alarms.sorted(by: Alarm.byPriorityThenSpec) {
            items.append(MenuSearchItem(
                title: alarm.name,
                icon: alarm.type.icon,
                keywords: alarmKeywords(alarm.type),
                kind: .alarm(.alarm(alarm.id)),
                subtitle: "Alarms"
            ))
        }
        let configuredTypes = Set(alarms.map(\.type))
        for type in AlarmType.allCases where !configuredTypes.contains(type) {
            items.append(MenuSearchItem(
                title: type.rawValue,
                icon: type.icon,
                keywords: alarmKeywords(type),
                kind: .alarm(.addAlarm(type)),
                subtitle: "Alarms → Add Alarm"
            ))
        }

        items.append(MenuSearchItem(title: "View Log", icon: "doc.text.magnifyingglass", keywords: ["logging"], kind: .viewLog))
        items.append(MenuSearchItem(title: "Share Logs", icon: "square.and.arrow.up", keywords: ["logging"], kind: .shareLogs))

        for link in supportLinks {
            items.append(MenuSearchItem(title: link.title, icon: link.icon, keywords: ["support", "community"], kind: .link(link.url)))
        }

        // Bottom-level settings inside each sub-screen. A hit opens the screen
        // that contains the setting.
        for (_, routes) in settingsSections {
            for route in routes {
                for leaf in route.leaves {
                    items.append(MenuSearchItem(
                        title: leaf.title,
                        icon: route.icon,
                        keywords: leaf.keywords,
                        kind: .settings(route),
                        subtitle: "Settings → \(route.title)"
                    ))
                }
            }
        }

        return items
    }

    static func filter(_ items: [MenuSearchItem], query: String) -> [MenuSearchItem] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }
        return items.filter { $0.matches(query) }
    }
}
