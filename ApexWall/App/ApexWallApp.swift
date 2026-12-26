import SwiftUI
#if os(iOS)
import UIKit
#endif

@main
struct ApexWallApp: App {
    init() {
        Self.configureSystemChrome()
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .preferredColorScheme(.dark)
                .tint(Color.white)
        }
    }

    private static func configureSystemChrome() {
        #if os(iOS)
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithDefaultBackground()
        tabAppearance.backgroundColor = UIColor(red: 0.03, green: 0.04, blue: 0.05, alpha: 0.92)
        tabAppearance.shadowColor = UIColor(white: 1.0, alpha: 0.08)

        let normalAttrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: UIColor(white: 0.48, alpha: 1.0)
        ]
        let selectedAttrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: UIColor.white
        ]
        tabAppearance.stackedLayoutAppearance.normal.iconColor = UIColor(white: 0.48, alpha: 1.0)
        tabAppearance.stackedLayoutAppearance.normal.titleTextAttributes = normalAttrs
        tabAppearance.stackedLayoutAppearance.selected.iconColor = UIColor.white
        tabAppearance.stackedLayoutAppearance.selected.titleTextAttributes = selectedAttrs
        tabAppearance.inlineLayoutAppearance.normal.iconColor = UIColor(white: 0.48, alpha: 1.0)
        tabAppearance.inlineLayoutAppearance.normal.titleTextAttributes = normalAttrs
        tabAppearance.inlineLayoutAppearance.selected.iconColor = UIColor.white
        tabAppearance.inlineLayoutAppearance.selected.titleTextAttributes = selectedAttrs
        tabAppearance.compactInlineLayoutAppearance.normal.iconColor = UIColor(white: 0.48, alpha: 1.0)
        tabAppearance.compactInlineLayoutAppearance.normal.titleTextAttributes = normalAttrs
        tabAppearance.compactInlineLayoutAppearance.selected.iconColor = UIColor.white
        tabAppearance.compactInlineLayoutAppearance.selected.titleTextAttributes = selectedAttrs

        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = UIColor.black
        navAppearance.shadowColor = UIColor(white: 1.0, alpha: 0.07)
        navAppearance.titleTextAttributes = [.foregroundColor: UIColor.white]
        navAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor.white]

        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance
        #endif
    }
}
