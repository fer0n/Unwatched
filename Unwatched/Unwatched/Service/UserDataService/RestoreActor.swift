//
//  RestoreActor.swift
//  Unwatched
//

import UnwatchedShared

actor RestoreActor: SharedContextActor {
    /// With a context of its own, so a failed restore leaves nothing behind in the shared one.
    func restore(_ backup: UnwatchedBackup, mode: BackupRestorer.Mode) throws {
        try SuspensionGuard.run("restore") {
            var restorer = BackupRestorer(context: DataProvider.newContext(), mode: mode)
            try restorer.restore(backup)
        }
    }
}
