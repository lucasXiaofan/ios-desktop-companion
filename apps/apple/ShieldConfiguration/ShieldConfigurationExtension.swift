import ManagedSettings
import ManagedSettingsUI
import UIKit

final class ShieldConfigurationExtension: ShieldConfigurationDataSource {
    override func configuration(
        shielding application: Application
    ) -> ShieldConfiguration {
        configuration()
    }

    override func configuration(
        shielding application: Application,
        in category: ActivityCategory
    ) -> ShieldConfiguration {
        configuration()
    }

    override func configuration(
        shielding webDomain: WebDomain
    ) -> ShieldConfiguration {
        configuration()
    }

    override func configuration(
        shielding webDomain: WebDomain,
        in category: ActivityCategory
    ) -> ShieldConfiguration {
        configuration()
    }

    private func configuration() -> ShieldConfiguration {
        ShieldConfiguration(
            backgroundBlurStyle: .systemUltraThinMaterialDark,
            backgroundColor: UIColor(red: 0.13, green: 0.11, blue: 0.12, alpha: 1),
            icon: UIImage(systemName: "flame.fill"),
            title: .init(
                text: "The companion noticed",
                color: .white
            ),
            subtitle: .init(
                text: "Your planned limit is complete. Return now to protect today’s reward.",
                color: .lightGray
            ),
            primaryButtonLabel: .init(
                text: "Return to focus",
                color: .white
            ),
            primaryButtonBackgroundColor: .systemOrange,
            secondaryButtonLabel: .init(
                text: "Not now",
                color: .lightGray
            )
        )
    }
}
