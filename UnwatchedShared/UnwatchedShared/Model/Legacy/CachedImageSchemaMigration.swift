//
//  CachedImageSchemaMigration.swift
//  UnwatchedShared
//

import SwiftData

/// Starts at 2.0.0's schema. A cache store from an older build matches no version here, fails
/// to open and is discarded by `DataProvider.localCacheContainer`, which is fine for derived data.
public enum CachedImageMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] {
        [
            CachedImageSchemaV2p4.self,
            CachedImageSchemaV2p5.self,
        ]
    }

    static let migrateCachedImageV2p4toV2p5 = MigrationStage.custom(
        fromVersion: CachedImageSchemaV2p4.self,
        toVersion: CachedImageSchemaV2p5.self,
        willMigrate: nil,
        didMigrate: nil
    )

    public static var stages: [MigrationStage] {
        [
            migrateCachedImageV2p4toV2p5
        ]
    }
}
