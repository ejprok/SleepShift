//
//  MainCoordinator.swift
//  SleepShift
//
//  Created by Edward Prokopik on 10/28/25.
//

import UIKit
import SwiftUI
import SwiftData
import EJComponent

class MainCoordinator: Coordinator {
    var childCoordinators: [Coordinator] = []
    let navigationController: UINavigationController
    let modelContainer: ModelContainer

    init(navigationController: UINavigationController, modelContainer: ModelContainer) {
        self.navigationController = navigationController
        self.modelContainer = modelContainer
    }

    func start() {
        if SleepShiftManager.shared.activeProgram != nil {
            showHome()
        } else {
            showOnboarding(animated: false)
        }
    }

    // MARK: - Onboarding

    func showOnboarding(animated: Bool = true) {
        let view = GoalFlowView(mode: .onboarding) { [weak self] draft in
            Task { @MainActor in
                await SleepShiftManager.shared.startProgram(draft)
                self?.showHome()
            }
        }
        navigationController.setNavigationBarHidden(true, animated: false)
        navigationController.setViewControllers([UIHostingController(rootView: view)], animated: animated)
    }

    // MARK: - Home

    func showHome() {
        let view = HomeView(
            manager: SleepShiftManager.shared,
            onShowHistory: { [weak self] in self?.showHistory() },
            onStartOver: { [weak self] in self?.showOnboarding() }
        )
        .modelContainer(modelContainer)

        navigationController.setNavigationBarHidden(false, animated: false)
        navigationController.setViewControllers([UIHostingController(rootView: view)], animated: true)
    }

    // MARK: - History

    func showHistory() {
        let view = HistoryView()
            .modelContainer(modelContainer)

        navigationController.pushViewController(UIHostingController(rootView: view), animated: true)
    }
}
