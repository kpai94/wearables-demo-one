//
//  Cool_ConciergeApp.swift
//  Cool Concierge
//
//  Created by Karthikeya Pai on 1/29/26.
//

import SwiftUI
import Foundation
import MWDATCore

@main
struct Cool_ConciergeApp: App {
    @State private var showSplash: Bool = true

    init() {
        do {
            try Wearables.configure()
        } catch {
            NSLog("[CoolConcierge] Failed to configure Wearables SDK: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                PureGreensHomeView()
                    .opacity(showSplash ? 0 : 1)

                if showSplash {
                    PureGreensSplashView()
                        .transition(.opacity)
                }
            }
            .task {
                // Keep splash short and snappy.
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                withAnimation(.easeInOut(duration: 0.25)) {
                    showSplash = false
                }
            }
        }
    }
}
