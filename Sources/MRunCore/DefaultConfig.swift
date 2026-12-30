import Foundation

public enum DefaultConfig {
    public static func make(
        homePath: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> AppConfig {
        let workspace = Workspace(
            name: "My Project",
            services: [
                Service(
                    name: "Web",
                    directory: "\(homePath)/Sites/my-project",
                    command: "pnpm dev"
                ),
            ]
        )

        var config = AppConfig(
            selectedWorkspaceID: workspace.id,
            selectedServiceByWorkspace: [
                workspace.id.uuidString: workspace.services[0].id,
            ],
            terminalTheme: .monokai,
            workspaces: [workspace]
        )
        config.normalizeSelections()
        return config
    }
}
