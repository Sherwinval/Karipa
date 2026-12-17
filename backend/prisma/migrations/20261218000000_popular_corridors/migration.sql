BEGIN;
ALTER TABLE "activities" ADD COLUMN "share_with_community" BOOLEAN NOT NULL DEFAULT true;

CREATE TABLE "popular_corridor_segments" (
    "id" TEXT PRIMARY KEY,
    "segmentKey" TEXT NOT NULL,
    "activityType" TEXT NOT NULL,
    "startLat" DOUBLE PRECISION NOT NULL,
    "startLng" DOUBLE PRECISION NOT NULL,
    "endLat" DOUBLE PRECISION NOT NULL,
    "endLng" DOUBLE PRECISION NOT NULL,
    "geom" geometry(LineString,4326) NOT NULL,
    "uniqueUserCount" INTEGER NOT NULL DEFAULT 0,
    "passCount" INTEGER NOT NULL DEFAULT 0,
    "activityTypes" TEXT[] NOT NULL,
    "lengthMeters" DOUBLE PRECISION NOT NULL,
    "areaLabel" TEXT NOT NULL,
    "isSeededDemo" BOOLEAN NOT NULL,
    "trimMeters" INTEGER NOT NULL,
    "tileX" INTEGER NOT NULL,
    "tileY" INTEGER NOT NULL,
    "updatedAt" TIMESTAMP(3) NOT NULL
);
CREATE UNIQUE INDEX "popular_corridor_segment_scope_key"
    ON "popular_corridor_segments" ("segmentKey", "activityType", "isSeededDemo", "trimMeters");
CREATE INDEX "popular_corridor_segments_activityType_tileX_tileY_idx"
    ON "popular_corridor_segments" ("activityType", "tileX", "tileY");
CREATE INDEX "popular_corridor_segments_geom_gix" ON "popular_corridor_segments" USING GIST ("geom");
CREATE INDEX "popular_corridor_segments_geography_gix" ON "popular_corridor_segments" USING GIST (("geom"::geography));

CREATE TABLE "popular_corridor_contributions" (
    "segmentId" TEXT NOT NULL REFERENCES "popular_corridor_segments"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    "activityHash" TEXT NOT NULL,
    "userHash" TEXT NOT NULL,
    "activityType" TEXT NOT NULL,
    PRIMARY KEY ("segmentId", "activityHash")
);
CREATE INDEX "popular_corridor_contributions_activityHash_idx" ON "popular_corridor_contributions" ("activityHash");

-- The application role owns these tables. Public clients use the thresholded API.
ALTER TABLE popular_corridor_segments ENABLE ROW LEVEL SECURITY;
ALTER TABLE popular_corridor_contributions ENABLE ROW LEVEL SECURITY;
COMMIT;
