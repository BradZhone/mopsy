import Foundation
import MopsyKit

/// The plugins that ship with Mopsy, in panel order.
public enum Builtins {
    /// `recordContainerActivity`: the menu bar app records when each compose project was last used; the CLI doesn't.
    public static func plugins(recordContainerActivity: URL? = nil) -> [ResourcePlugin] {
        [LeftoversPlugin(), JobsPlugin(), AppsPlugin(), AgentsPlugin(), LocalModelsPlugin(),
         ContainersPlugin(storeURL: recordContainerActivity), VMsPlugin(), DevServicesPlugin(), DiskPlugin()]
            + PackPlugin.load().plugins
    }
}
